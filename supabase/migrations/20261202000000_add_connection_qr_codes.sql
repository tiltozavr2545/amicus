create table public.connection_qr_codes (
  owner_id uuid primary key references public.users(id) on delete cascade,
  code text not null unique,
  expires_at timestamptz not null,
  redeemed_at timestamptz,
  redeemed_by uuid references public.users(id) on delete set null
);

alter table public.connection_qr_codes enable row level security;
revoke all on table public.connection_qr_codes from public, anon, authenticated;

create trigger reject_write_when_banned
  before insert on public.connection_qr_codes
  for each row execute function public.reject_write_when_banned();

create function public.create_connection_qr()
returns text
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_code text;
begin
  if v_me is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  -- The upsert serializes issuance and redemption on the owner's single row.
  -- Reopening the screen or retrying a request keeps a still usable code.
  insert into connection_qr_codes as qr (owner_id, code, expires_at)
  values (v_me, encode(gen_random_bytes(16), 'hex'), clock_timestamp() + interval '5 minutes')
  on conflict (owner_id) do update
     set code = excluded.code,
         expires_at = clock_timestamp() + interval '5 minutes',
         redeemed_at = null,
         redeemed_by = null
   where qr.redeemed_at is not null or qr.expires_at <= clock_timestamp()
  returning code into v_code;

  if not found then
    select code into strict v_code from connection_qr_codes where owner_id = v_me;
  end if;

  return v_code;
end;
$$;

create function public.get_connection_qr_status(p_code text)
returns text
language sql
security definer
set search_path = public, pg_temp
as $$
  select coalesce((
    select case
      when redeemed_at is not null then 'connected'
      when expires_at <= clock_timestamp() then 'expired'
      else 'pending'
    end
    from connection_qr_codes
    where owner_id = auth.uid() and code = p_code
  ), 'expired');
$$;

create function public.redeem_connection_qr(p_code text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_qr connection_qr_codes%rowtype;
  v_name text;
  v_banned_until timestamptz;
begin
  if v_me is null then
    raise exception 'Not authenticated' using errcode = '42501';
  end if;

  select write_banned_until into v_banned_until
    from user_moderation where user_id = v_me and write_banned_until > now();
  if found then
    raise exception 'Writing is restricted for this account'
      using errcode = 'AMB01',
            detail = to_char(v_banned_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  end if;

  select * into v_qr from connection_qr_codes where code = p_code for update;
  if not found or v_qr.expires_at <= clock_timestamp() then
    raise exception 'QR code unavailable' using errcode = 'PT404';
  end if;

  if v_qr.owner_id = v_me then
    raise exception 'Cannot redeem your own QR code' using errcode = 'PT422';
  end if;

  if public.is_blocked_pair(v_me, v_qr.owner_id)
     or public.is_write_banned(v_qr.owner_id) then
    raise exception 'QR code unavailable' using errcode = 'PT404';
  end if;

  if v_qr.redeemed_at is not null and v_qr.redeemed_by is distinct from v_me then
    raise exception 'QR code already used' using errcode = 'PT409';
  end if;

  -- A retry from the original scanner can recover a lost success response
  -- without recreating a connection that has since been removed.
  if v_qr.redeemed_at is not null then
    if not public.are_connected(v_me, v_qr.owner_id) then
      raise exception 'QR code already used' using errcode = 'PT409';
    end if;
  else
    insert into connections (user_a_id, user_b_id, method)
    values (least(v_me, v_qr.owner_id), greatest(v_me, v_qr.owner_id), 'qr_code')
    on conflict (user_a_id, user_b_id) do nothing;

    -- Someone who is already connected leaves the code available.
    if found then
      update connection_qr_codes
         set redeemed_at = clock_timestamp(), redeemed_by = v_me
       where owner_id = v_qr.owner_id;
    end if;
  end if;

  select name into strict v_name from users where id = v_qr.owner_id;
  return v_name;
end;
$$;

revoke execute on function public.create_connection_qr() from public, anon, authenticated;
revoke execute on function public.get_connection_qr_status(text) from public, anon, authenticated;
revoke execute on function public.redeem_connection_qr(text) from public, anon, authenticated;
grant execute on function public.create_connection_qr() to authenticated;
grant execute on function public.get_connection_qr_status(text) to authenticated;
grant execute on function public.redeem_connection_qr(text) to authenticated;
