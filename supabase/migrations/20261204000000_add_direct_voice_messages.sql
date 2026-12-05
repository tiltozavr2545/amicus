-- Voice metadata travels in the message row with Realtime. Keeping it
-- outside the photo/video array preserves the existing gallery contract.
alter table public.room_messages
  add column voice jsonb,
  drop constraint room_messages_text_not_blank,
  add constraint room_messages_text_not_blank check (
    deleted_at is not null or btrim(text) <> ''
    or jsonb_array_length(media) > 0 or voice is not null
  ),
  add constraint room_messages_voice_shape check (
    voice is null or coalesce(
      deleted_at is null
      and media = '[]'::jsonb
      and client_token is not null
      and jsonb_typeof(voice) = 'object'
      and octet_length(voice::text) <= 400
      and jsonb_typeof(voice -> 'storage_path') = 'string'
      and split_part(voice ->> 'storage_path', '/', 5)
          ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]m4a$'
      and voice ->> 'storage_path' = concat(
        'messages/', room_id, '/', author_id, '/', client_token, '/',
        split_part(voice ->> 'storage_path', '/', 5)
      )
      and jsonb_typeof(voice -> 'duration_ms') = 'number'
      and case when voice ->> 'duration_ms' ~ '^[1-9][0-9]{0,5}$'
        then (voice ->> 'duration_ms')::int between 250 and 300000
        else false end
      and jsonb_typeof(voice -> 'waveform') = 'string'
      and voice ->> 'waveform' ~ '^[0-9a-f]{48}$'
      and (voice - 'storage_path' - 'duration_ms' - 'waveform') = '{}'::jsonb,
      false
    )
  );

grant insert (voice) on public.room_messages to authenticated;

-- The room type is server-owned and immutable for a room's lifetime.
create function public.check_direct_room_voice()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not exists (
    select 1 from public.rooms r where r.id = new.room_id and r.is_direct
  ) then
    raise exception 'Voice messages require a direct chat' using errcode = 'PT422';
  end if;
  return new;
end;
$function$;

revoke all on function public.check_direct_room_voice() from public, anon, authenticated;

create trigger check_direct_room_voice
  before insert or update of voice, room_id on public.room_messages
  for each row when (new.voice is not null)
  execute function public.check_direct_room_voice();

update storage.buckets
   set allowed_mime_types = array_append(allowed_mime_types, 'audio/mp4')
 where id = 'media'
   and not ('audio/mp4' = any(allowed_mime_types));

-- Reserve the new extension for the existing author-owned upload policy
-- within direct rooms. Ordinary photo/video uploads retain their policies.
create policy "Audio objects belong to direct chats"
  on storage.objects as restrictive
  for insert to authenticated
  with check (
    bucket_id <> 'media'
    or lower(right(name, 4)) <> '.m4a'
    or (
      split_part(name, '/', 1) = 'messages'
      and split_part(name, '/', 3) = (select auth.uid())::text
      and name ~ '^messages/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}[.]m4a$'
      and split_part(name, '/', 2) in (
        select r.id::text from public.rooms r where r.is_direct
      )
    )
  );

-- A pending recording is private until a live message references its path.
create or replace function public.room_message_media_visible(p_path text)
returns boolean
language sql
stable security definer
set search_path = public, pg_temp
as $function$
  select exists (
    select 1
      from room_messages m
     where m.room_id = case
       when split_part(p_path, '/', 2)
         ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         then split_part(p_path, '/', 2)::uuid
       end
       and m.hidden_at is null
       and m.deleted_at is null
       and case when lower(right(p_path, 4)) = '.m4a'
         then m.voice ->> 'storage_path' = p_path
           and m.room_id in (select public.my_room_ids())
         else exists (
              select 1 from jsonb_array_elements(m.media) item
               where item.value ->> 'storage_path' = p_path
                  or item.value ->> 'poster_path' = p_path
            )
         end
  );
$function$;

create or replace function public.delete_own_room_message(p_message_id uuid)
 RETURNS TABLE(storage_path text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_media jsonb;
  v_voice_path text;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  select m.media, m.voice ->> 'storage_path' into v_media, v_voice_path
    from room_messages m
   where m.id = p_message_id
     and m.author_id = auth.uid()
     and m.deleted_at is null
   for update;

  if not found then
    if not exists (
      select 1 from room_messages
       where id = p_message_id and author_id = auth.uid()
    ) then
      raise exception 'Message not found' using errcode = 'PT404';
    end if;
    return;
  end if;

  update room_messages
     set deleted_at = now(),
         text = '',
         media = '[]'::jsonb,
         voice = null
   where id = p_message_id;

  return query
    select path
      from (
        select item.value ->> 'storage_path' as path
          from jsonb_array_elements(v_media) item
        union all
        select nullif(item.value ->> 'poster_path', '')
          from jsonb_array_elements(v_media) item
        union all
        select v_voice_path
      ) gone
     where path is not null;
end;
$function$;

create or replace function public.moderate_content(
  p_kind text, p_target_id uuid, p_action text, p_notify_author boolean, p_note text
)
returns void
language plpgsql
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_table text := case p_kind
    when 'post' then 'posts'
    when 'comment' then 'comments'
    when 'room_message' then 'room_messages'
  end;
  v_author uuid;
begin
  if v_table is null or p_action is null or p_action not in ('hide', 'unhide', 'delete') then
    raise exception 'Invalid moderation action' using errcode = 'PT422';
  end if;

  if p_action in ('hide', 'unhide') then
    execute format('update public.%I set hidden_at = $2 where id = $1 returning author_id', v_table)
       into v_author using p_target_id, case when p_action = 'hide' then now() end;
  elsif p_kind = 'post' then
    delete from public.posts where id = p_target_id returning author_id into v_author;
  elsif p_kind = 'comment' then
    update public.comments set deleted_at = now(), text = ''
     where id = p_target_id returning author_id into v_author;
  else
    update public.room_messages set deleted_at = now(), text = '', media = '[]'::jsonb, voice = null
     where id = p_target_id returning author_id into v_author;
  end if;

  if v_author is null then
    raise exception 'Content not found' using errcode = 'PT404';
  end if;

  if p_notify_author and p_action <> 'unhide' then
    insert into public.notification_outbox (user_id, kind, payload)
    values (v_author, 'moderation_notice',
      case when nullif(btrim(p_note), '') is null then '{}'::jsonb
           else jsonb_build_object('note', btrim(p_note)) end);
  end if;
end;
$function$;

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
     )
   order by o.name
   limit 100;
$function$;

-- The extra result column is additive for existing app releases.
drop function public.my_rooms();
create or replace function public.my_rooms()
 RETURNS TABLE(id uuid, name text, avatar_path text, is_direct boolean, owner_id uuid, created_at timestamp with time zone, last_message_at timestamp with time zone, last_message_text text, last_message_author_id uuid, last_message_has_media boolean, unread_count integer, notifications_muted boolean, members jsonb, last_message_has_voice boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select r.id,
         r.name,
         r.avatar_path,
         r.is_direct,
         public.room_owner_id(r.id),
         r.created_at,
         msg.created_at,
         msg.text,
         msg.author_id,
         msg.has_media,
         unread.n,
         me.notifications_muted,
         mem.members,
         coalesce(msg.has_voice, false)
    from rooms r
    join room_members me on me.room_id = r.id and me.user_id = auth.uid()
    left join lateral (
      select m.created_at, m.text, m.author_id,
             (jsonb_array_length(m.media) > 0 or m.voice is not null) as has_media,
             m.voice is not null as has_voice
        from room_messages m
       where m.room_id = r.id and m.deleted_at is null and m.hidden_at is null
       order by m.created_at desc, m.id desc
       limit 1
    ) msg on true
    cross join lateral (
      select count(*)::int as n
        from room_messages m
       where m.room_id = r.id
         and m.deleted_at is null
         and m.hidden_at is null
         and m.author_id <> auth.uid()
         and m.created_at > me.last_read_at
    ) unread
    cross join lateral (
      select jsonb_agg(
               jsonb_build_object('id', u.id, 'name', u.name, 'avatar_path', u.avatar_path)
               order by m2.seq
             ) as members
        from room_members m2
        join users u on u.id = m2.user_id
       where m2.room_id = r.id
    ) mem
   order by coalesce(msg.created_at, r.created_at) desc, r.id desc;
$function$;

revoke all on function public.my_rooms() from public, anon, authenticated;
grant execute on function public.my_rooms() to authenticated;
