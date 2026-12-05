-- A hidden message is no longer visible to its Postgres Changes subscribers.
-- Publish a room-scoped refresh signal that remains visible to room members.
-- The primary key is opaque because Realtime DELETE events bypass RLS.
create table public.room_message_visibility_changes (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null unique references public.rooms(id) on delete cascade,
  revision bigint not null default 1
);

alter table public.room_message_visibility_changes enable row level security;
revoke all on public.room_message_visibility_changes from public, anon, authenticated;
grant select on public.room_message_visibility_changes to authenticated;

create policy "Room members can read message visibility changes"
  on public.room_message_visibility_changes for select to authenticated
  using (room_id in (select public.my_room_ids()));

alter publication supabase_realtime add table public.room_message_visibility_changes;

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
  v_exists boolean;
  v_room uuid;
begin
  if v_table is null or p_action is null or p_action not in ('hide', 'unhide', 'delete') then
    raise exception 'Invalid moderation action' using errcode = 'PT422';
  end if;

  if p_action in ('hide', 'unhide') then
    execute format(
      'update public.%I set hidden_at = $2
        where id = $1 and (hidden_at is null) = ($2 is not null) %s
        returning author_id',
      v_table,
      case when p_kind <> 'post' then 'and deleted_at is null' else '' end
    ) into v_author using p_target_id, case when p_action = 'hide' then now() end;
  elsif p_kind = 'post' then
    delete from public.posts where id = p_target_id returning author_id into v_author;
  elsif p_kind = 'comment' then
    update public.comments set deleted_at = now(), text = ''
     where id = p_target_id and deleted_at is null returning author_id into v_author;
  else
    update public.room_messages set deleted_at = now(), text = '', media = '[]'::jsonb, voice = null
     where id = p_target_id and deleted_at is null returning author_id, room_id into v_author, v_room;
  end if;

  if v_author is null then
    -- Retrying a completed action on an existing row has no side effects.
    execute format('select exists (select 1 from public.%I where id = $1)', v_table)
       into v_exists using p_target_id;
    if v_exists then
      return;
    end if;
    raise exception 'Content not found' using errcode = 'PT404';
  end if;

  if p_kind = 'room_message' then
    if v_room is null then
      select room_id into strict v_room from public.room_messages where id = p_target_id;
    end if;
    insert into public.room_message_visibility_changes as changes (room_id)
    values (v_room)
    on conflict (room_id) do update set revision = changes.revision + 1;
  end if;

  if p_notify_author and p_action <> 'unhide' then
    insert into public.notification_outbox (user_id, kind, payload)
    values (v_author, 'moderation_notice',
      case when nullif(btrim(p_note), '') is null then '{}'::jsonb
           else jsonb_build_object('note', btrim(p_note)) end);
  end if;
end;
$function$;

grant select, insert, update on public.room_message_visibility_changes to service_role;
