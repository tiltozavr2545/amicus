-- Only the current shared wallpaper is readable. Local overrides never
-- enter this table. The opaque primary key keeps room IDs out of Realtime
-- delete payloads, which cannot be filtered by row-level security.
create table public.room_wallpapers (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null unique references public.rooms(id) on delete cascade,
  storage_path text unique,
  constraint room_wallpaper_path_shape check (
    storage_path is null or (
      split_part(storage_path, '/', 2) = room_id::text
      and storage_path ~ '^wallpapers/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}[.]png$'
    )
  )
);

alter table public.room_wallpapers enable row level security;
revoke all on public.room_wallpapers from public, anon, authenticated;
grant select on public.room_wallpapers to authenticated;

create policy "Room members can read the shared wallpaper"
  on public.room_wallpapers for select to authenticated
  using (room_id in (select public.my_room_ids()));

create policy "Room wallpaper editors can upload a wallpaper"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'media'
    and name ~ '^wallpapers/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}[.]png$'
    and split_part(name, '/', 3) = (select auth.uid())::text
    and exists (
      select 1 from public.rooms r
       where r.id::text = split_part(objects.name, '/', 2)
         and (r.is_direct or public.owns_room(r.id))
    )
  );

create policy "Room members can read the current wallpaper object"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'media'
    and split_part(name, '/', 1) = 'wallpapers'
    and exists (
      select 1 from public.room_wallpapers w where w.storage_path = objects.name
    )
  );

create function public.set_room_wallpaper(p_room_id uuid, p_storage_path text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_user uuid := auth.uid();
  v_direct boolean;
  v_banned_until timestamptz;
begin
  -- Serialize changes to the same room and scope the lookup to the caller.
  select r.is_direct into v_direct
    from public.rooms r
   where r.id = p_room_id
     and r.id in (select public.my_room_ids())
   for no key update;
  if not found or (not v_direct and public.room_owner_id(p_room_id) is distinct from v_user) then
    raise exception 'Room not found or wallpaper cannot be edited' using errcode = 'PT404';
  end if;

  select m.write_banned_until into v_banned_until
    from public.user_moderation m
   where m.user_id = v_user and m.write_banned_until > now();
  if found then
    raise exception 'Writing is restricted for this account'
      using errcode = 'AMB01',
            detail = to_char(v_banned_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  end if;

  if p_storage_path is not null then
    -- Active paths can be retried. A new reference must point to a recent
    -- upload so it cannot race the orphan reaper's 24-hour cutoff.
    if p_storage_path is distinct from concat(
      'wallpapers/', p_room_id, '/', v_user, '/', split_part(p_storage_path, '/', 4)
    )
    or split_part(p_storage_path, '/', 4) !~ '^[0-9a-f-]{36}[.]png$'
    or not exists (
      select 1 from storage.objects o
       where o.bucket_id = 'media' and o.name = p_storage_path
         and o.metadata ->> 'mimetype' = 'image/png'
         and case when o.metadata ->> 'size' ~ '^[0-9]{1,7}$'
           then (o.metadata ->> 'size')::int between 1 and 8388608
           else false end
         and (
           o.created_at > now() - interval '1 hour'
           or exists (
             select 1 from public.room_wallpapers w
              where w.room_id = p_room_id and w.storage_path = p_storage_path
           )
         )
    ) then
      raise exception 'Wallpaper upload could not be used' using errcode = 'PT422';
    end if;
  end if;

  -- Clearing the wallpaper publishes an update instead of a delete, so the
  -- room filter and RLS still apply and connected clients hear the reset.
  insert into public.room_wallpapers as w (room_id, storage_path)
  values (p_room_id, p_storage_path)
  on conflict (room_id) do update set storage_path = excluded.storage_path
    where w.storage_path is distinct from excluded.storage_path;
end;
$function$;

revoke all on function public.set_room_wallpaper(uuid, text) from public, anon, authenticated;
grant execute on function public.set_room_wallpaper(uuid, text) to authenticated;

alter publication supabase_realtime add table public.room_wallpapers;

-- Preserve the existing orphan rules and collect replaced wallpapers,
-- abandoned uploads and wallpapers of deleted rooms in the same batch.
create or replace function public.orphaned_media_paths()
 RETURNS SETOF text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select o.name
    from storage.objects o
   where o.bucket_id = 'media'
     and o.created_at < now() - interval '24 hours'
     and (
       (
         (storage.foldername(o.name))[1] in ('posts', 'avatars')
         and (storage.foldername(o.name))[2] ~
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         and not exists (
           select 1 from post_media m
            where m.storage_path = o.name or m.poster_path = o.name
         )
         and not exists (
           select 1 from profile_photos p where p.storage_path = o.name
         )
         and not exists (
           select 1 from users u where u.avatar_path = o.name
         )
       )
       or (
         (storage.foldername(o.name))[1] = 'messages'
         and (storage.foldername(o.name))[2] ~
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         and not exists (
           select 1
             from room_messages m
            where m.room_id::text = (storage.foldername(o.name))[2]
              and (m.voice ->> 'storage_path' = o.name or exists (
                select 1 from jsonb_array_elements(m.media) item
                 where item.value ->> 'storage_path' = o.name
                    or item.value ->> 'poster_path' = o.name
              ))
         )
       )
       or (
         (storage.foldername(o.name))[1] = 'rooms'
         and (storage.foldername(o.name))[2] ~
             '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         and not exists (
           select 1 from rooms r where r.avatar_path = o.name
         )
       )
       or (
         split_part(o.name, '/', 1) = 'wallpapers'
         and not exists (
           select 1 from room_wallpapers w where w.storage_path = o.name
         )
       )
     )
   order by o.name
   limit 100;
$function$;
