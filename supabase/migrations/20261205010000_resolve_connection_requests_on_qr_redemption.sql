-- Serialize a new room request with QR redemption for the same pair.
create function public.lock_connection_request_pair(p_a uuid, p_b uuid)
returns void
language sql
set search_path = pg_catalog, pg_temp
as $function$
  select pg_advisory_xact_lock(hashtextextended(
    'connection_requests:' || least(p_a, p_b)::text || ':' || greatest(p_a, p_b)::text, 0
  ));
$function$;

revoke all on function public.lock_connection_request_pair(uuid, uuid)
  from public, anon, authenticated, service_role;

create or replace function public.request_connection(p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_me uuid := auth.uid();
  v_incoming connection_requests%rowtype;
  v_inserted int;
  v_my_name text;
begin
  if v_me is null then
    raise exception 'Not authenticated';
  end if;

  if p_user_id is null or p_user_id = v_me then
    raise exception 'Cannot request yourself' using errcode = 'PT422';
  end if;

  if not public.shares_room_with_caller(p_user_id)
     or public.is_blocked_pair(v_me, p_user_id) then
    raise exception 'Not available' using errcode = 'PT403';
  end if;

  perform public.lock_connection_request_pair(v_me, p_user_id);
  if public.are_connected(v_me, p_user_id) then
    raise exception 'Already connected' using errcode = 'PT409';
  end if;

  select name into v_my_name from users where id = v_me;

  -- A reciprocal request accepts the waiting request.
  select * into v_incoming
    from connection_requests
   where requester_id = p_user_id
     and recipient_id = v_me
     and status = 'pending'
   for update;

  if found then
    insert into connections (user_a_id, user_b_id, method)
    values (least(v_me, p_user_id), greatest(v_me, p_user_id), 'connection_request')
    on conflict (user_a_id, user_b_id) do nothing;

    update connection_requests
       set status = 'accepted', responded_at = now()
     where id = v_incoming.id;

    insert into notification_outbox (user_id, kind, payload)
    values (p_user_id, 'connection_accepted',
            jsonb_build_object('user_id', v_me, 'user_name', v_my_name));

    return 'connected';
  end if;

  insert into connection_requests (requester_id, recipient_id)
  values (v_me, p_user_id)
  on conflict (requester_id, recipient_id) do nothing;

  get diagnostics v_inserted = row_count;

  if v_inserted = 0 then
    raise exception 'Already requested' using errcode = 'PT409';
  end if;

  insert into notification_outbox (user_id, kind, payload)
  values (p_user_id, 'connection_request',
          jsonb_build_object('user_id', v_me, 'user_name', v_my_name));

  return 'requested';
end;
$function$;

create or replace function public.redeem_connection_qr(p_code text)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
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

  perform public.lock_connection_request_pair(v_me, v_qr.owner_id);
  -- Request acceptance locks the request before it writes the connection.
  perform 1 from connection_requests
   where status = 'pending'
     and ((requester_id = v_me and recipient_id = v_qr.owner_id)
          or (requester_id = v_qr.owner_id and recipient_id = v_me))
   order by id for update;
  if v_qr.expires_at <= clock_timestamp() then
    raise exception 'QR code unavailable' using errcode = 'PT404';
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

  update connection_requests
     set status = 'accepted', responded_at = now()
   where status = 'pending'
     and ((requester_id = v_me and recipient_id = v_qr.owner_id)
          or (requester_id = v_qr.owner_id and recipient_id = v_me));

  select name into strict v_name from users where id = v_qr.owner_id;
  return v_name;
end;
$function$;

-- Repair requests that were left pending by an earlier QR redemption.
update public.connection_requests r
   set status = 'accepted', responded_at = clock_timestamp()
  from public.connections c
 where r.status = 'pending'
   and c.method = 'qr_code'
   and c.user_a_id = least(r.requester_id, r.recipient_id)
   and c.user_b_id = greatest(r.requester_id, r.recipient_id);
