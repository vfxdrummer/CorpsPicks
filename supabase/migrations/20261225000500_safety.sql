-- Keeps names friendly: a word filter, reports for the admin page, and blocking.

create table private.blocked_terms (term text primary key, whole_word boolean not null);
insert into private.blocked_terms (term, whole_word) values
  ('fuck', false), ('shit', false), ('cunt', false), ('nigger', false), ('nigga', false), ('faggot', false),
  ('bitch', false), ('asshole', false), ('whore', false), ('slut', false), ('rapist', true), ('pedophile', false),
  ('paedophile', false), ('porn', false), ('penis', false), ('vagina', false), ('wetback', false), ('hitler', false),
  ('retard', false), ('molest', false), ('jizz', false), ('dildo', false), ('blowjob', false), ('masturbat', false),
  ('killyourself', false), ('corpspicks', false), ('moderator', false),
  ('fag', true), ('fags', true), ('kike', true), ('kikes', true), ('chink', true), ('chinks', true),
  ('spic', true), ('spics', true), ('dyke', true), ('tranny', true), ('coon', true), ('gook', true),
  ('cock', true), ('cocks', true), ('cum', true), ('tits', true), ('boob', true), ('boobs', true),
  ('sex', true), ('sexy', true), ('ass', true), ('asses', true), ('arse', true), ('nazi', true),
  ('nazis', true), ('kkk', true), ('rape', true), ('kys', true), ('pedo', true), ('wank', true),
  ('twat', true), ('admin', true);

create table private.reports (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('player', 'league')),
  reporter uuid references auth.users (id) on delete set null,
  reported_user uuid not null references auth.users (id) on delete cascade,
  league_id uuid references public.leagues (id) on delete set null,
  text_seen text not null,
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index reports_open on private.reports (created_at) where resolved_at is null;
create index reports_user on private.reports (reported_user);
create index reports_reporter on private.reports (reporter);
create index reports_league on private.reports (league_id);

create table private.blocks (
  blocker uuid not null references auth.users (id) on delete cascade,
  blocked uuid not null references auth.users (id) on delete cascade,
  primary key (blocker, blocked)
);
create index blocks_blocked on private.blocks (blocked);

-- Banned players keep their own picks, but can't be in leagues or change their name.
create table private.bans (user_id uuid primary key references auth.users (id) on delete cascade);

alter table private.blocked_terms enable row level security;
alter table private.reports enable row level security;
alter table private.blocks enable row level security;
alter table private.bans enable row level security;

-- ---------------------------------------------------------------- helpers

-- Sees through capitals, accents, spacing, look-alike characters and stretched-out letters.
create function private.is_clean(p_text text) returns boolean
language sql stable set search_path = '' as $$
  with plain as (
    select translate(lower(p_text), '013457@$!|àáâãäåèéêëìíîïòóôõöùúûüñç', 'oieastasiiaaaaaaeeeeiiiiooooouuuunc') as t
  ), forms as (
    select regexp_replace(t, '[^a-z]', '', 'g') as joined, ' ' || regexp_replace(t, '[^a-z]+', ' ', 'g') || ' ' as words from plain
  )
  select not exists (
    select 1 from private.blocked_terms b, forms f
    where case when b.whole_word then f.words like '% ' || b.term || ' %' or f.joined = b.term
               else f.joined like '%' || b.term || '%'
                 or regexp_replace(f.joined, '(.)\1{2,}', '\1', 'g') like '%' || b.term || '%' end)
$$;

create function private.require_playing(p_user uuid) returns void
language plpgsql stable set search_path = '' as $$
begin
  if exists (select 1 from private.bans where user_id = p_user) then
    raise exception 'This account can''t use leagues because of a report';
  end if;
end $$;

-- A blocked player's name is hidden from the person who blocked them.
create function private.shown_name(p_user uuid, p_name text) returns text
language sql stable set search_path = '' as $$
  select case when exists (select 1 from private.blocks where blocker = auth.uid() and blocked = p_user)
              then 'Blocked player' else p_name end
$$;

create function private.require_admin() returns void
language plpgsql stable set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'Only an admin can do this' using errcode = '42501'; end if;
end $$;

-- ---------------------------------------------------------------- same functions, now with the checks

create or replace function public.set_display_name(p_name text) returns text
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_name text := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
begin
  if v_name is null or char_length(v_name) not between 2 and 24 then raise exception 'Names are 2 to 24 characters'; end if;
  perform private.require_playing(v_user);
  if not private.is_clean(v_name) then raise exception 'Choose a different name'; end if;
  insert into public.profiles values (v_user, v_name)
  on conflict (user_id) do update set display_name = excluded.display_name;
  return v_name;
end $$;

create or replace function public.create_league(p_name text, p_circuit text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := private.require_user(); v_id uuid; v_code text; v_season int;
  v_name text := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
  letters constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  perform 1 from public.profiles where user_id = v_user for update;
  if not found then raise exception 'Choose your name first'; end if;
  if v_name is null or char_length(v_name) not between 2 and 32 then raise exception 'League names are 2 to 32 characters'; end if;
  perform private.require_playing(v_user);
  if not private.is_clean(v_name) then raise exception 'Choose a different league name'; end if;
  if (select count(*) from public.league_members where user_id = v_user) >= 20 then
    raise exception 'You can be in up to 20 leagues';
  end if;
  -- The season of the next show, so a league made in December is for the coming year.
  select extract(year from min(starts_at)) into v_season from public.events
    where published and circuit = p_circuit and starts_at > now();
  v_season := coalesce(v_season, extract(year from now()));
  loop
    select string_agg(substr(letters, 1 + get_byte(extensions.gen_random_bytes(1), 0) % 32, 1), '') into v_code
      from generate_series(1, 6);
    insert into public.leagues (name, code, circuit, season, owner_id)
      values (v_name, v_code, p_circuit, v_season, v_user) on conflict (code) do nothing returning id into v_id;
    exit when v_id is not null;
  end loop;
  insert into public.league_members (league_id, user_id) values (v_id, v_user);
  return v_id;
end $$;

create or replace function public.join_league(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_id uuid;
begin
  perform 1 from public.profiles where user_id = v_user for update;
  if not found then raise exception 'Choose your name first'; end if;
  perform private.require_playing(v_user);
  select id into v_id from public.leagues where code = upper(regexp_replace(p_code, '[^A-Za-z0-9]', '', 'g')) for update;
  -- Someone the owner blocked gets the same answer as a wrong code.
  if v_id is null or exists (select 1 from private.blocks b join public.leagues l on l.owner_id = b.blocker
                             where l.id = v_id and b.blocked = v_user) then
    raise exception 'No league has that code';
  end if;
  if exists (select 1 from public.league_members where league_id = v_id and user_id = v_user) then return v_id; end if;
  if (select count(*) from public.league_members where league_id = v_id) >= 100 then raise exception 'That league is full'; end if;
  if (select count(*) from public.league_members where user_id = v_user) >= 20 then
    raise exception 'You can be in up to 20 leagues';
  end if;
  insert into public.league_members (league_id, user_id) values (v_id, v_user);
  return v_id;
end $$;

create or replace function public.season_leaderboard(p_league_id uuid)
returns table (user_id uuid, display_name text, is_me boolean, place int, points int, gold int, silver int, bronze int)
language sql stable security definer set search_path = '' as $$
  select b.user_id, private.shown_name(b.user_id, p.display_name), b.user_id = private.require_member(p_league_id), b.place, b.points, b.gold, b.silver, b.bronze
  from private.season_board(p_league_id) b join public.profiles p on p.user_id = b.user_id
  order by b.place, lower(p.display_name)
$$;

create or replace function public.contest_leaderboard(p_league_id uuid, p_contest_id uuid)
returns table (user_id uuid, display_name text, is_me boolean, has_pick boolean, ranking uuid[], scores jsonb,
               place int, points int, maximum int)
language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := private.require_member(p_league_id); v_locked boolean;
begin
  select private.is_locked(c.id) into v_locked from public.contests c
    join public.events e on e.id = c.event_id join public.leagues l on l.id = p_league_id
    where c.id = p_contest_id and e.published and e.circuit = l.circuit;
  if v_locked is null then raise exception 'That contest isn''t available' using errcode = 'PT404'; end if;
  return query
  select m.user_id, private.shown_name(m.user_id, f.display_name), m.user_id = v_user, p.user_id is not null,
    case when v_locked or m.user_id = v_user then p.ranking end,
    case when v_locked or m.user_id = v_user then p.scores end,
    case when s.points is not null then
      (rank() over (order by s.points desc nulls last, s.tiebreaker asc nulls last))::int end,
    s.points, s.maximum
  from public.league_members m
  join public.profiles f on f.user_id = m.user_id
  left join public.picks p on p.user_id = m.user_id and p.contest_id = p_contest_id
  left join private.pick_points(array(select x.user_id from public.league_members x where x.league_id = p_league_id),
                                array[p_contest_id]) s on s.user_id = m.user_id
  where m.league_id = p_league_id
  order by s.points desc nulls last, s.tiebreaker asc nulls last, (p.user_id is null), lower(f.display_name);
end $$;

create or replace function public.show_results(p_league_id uuid)
returns table (event_id uuid, user_id uuid, display_name text, is_me boolean, place int, points int, maximum int)
language sql stable security definer set search_path = '' as $$
  with me as (select private.require_member(p_league_id) as id),
  contests as (
    select c.id, c.event_id, e.points_multiplier from public.contests c join public.events e on e.id = c.event_id
    join public.leagues l on l.id = p_league_id
    where e.published and e.circuit = l.circuit and extract(year from e.starts_at at time zone e.time_zone) = l.season
  ), available as (
    -- The most anyone could have earned, counting classes a player skipped.
    select x.event_id, sum((x.picks * 15 + 5) * x.points_multiplier)::int as maximum
    from (select c.event_id, c.points_multiplier, least(5, count(*)) as picks
          from contests c join public.entries n on n.contest_id = c.id
          group by c.event_id, c.points_multiplier, c.id having count(n.score) > 0) x
    group by x.event_id
  ), totals as (
    select c.event_id, s.user_id, sum(s.points * c.points_multiplier)::int as points
    from private.pick_points(array(select m.user_id from public.league_members m where m.league_id = p_league_id),
                             array(select id from contests)) s
    join contests c on c.id = s.contest_id
    group by c.event_id, s.user_id
  )
  select t.event_id, t.user_id, private.shown_name(t.user_id, p.display_name), t.user_id = me.id,
    (rank() over (partition by t.event_id order by t.points desc))::int, t.points, a.maximum
  from me cross join totals t
  join available a on a.event_id = t.event_id
  join public.profiles p on p.user_id = t.user_id
  order by t.event_id, t.points desc, lower(p.display_name)
$$;

-- ---------------------------------------------------------------- reporting and blocking

-- Without a player, this reports the league's own name.
create function public.report_name(p_league_id uuid, p_user_id uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_member(p_league_id); v_target uuid; v_text text; v_kind text;
begin
  if p_user_id is null then
    select 'league', owner_id, name into v_kind, v_target, v_text from public.leagues where id = p_league_id;
  else
    select 'player', m.user_id, p.display_name into v_kind, v_target, v_text
      from public.league_members m join public.profiles p on p.user_id = m.user_id
      where m.league_id = p_league_id and m.user_id = p_user_id;
  end if;
  if v_target is null then raise exception 'That player has left the league'; end if;
  if v_target = v_user then raise exception 'You can''t report yourself'; end if;
  -- One open report per person for the same thing, and a limit so nobody can flood the list.
  if exists (select 1 from private.reports where reporter = v_user and kind = v_kind and reported_user = v_target
             and league_id = p_league_id and resolved_at is null) then return; end if;
  if (select count(*) from private.reports where reporter = v_user and created_at > now() - interval '1 day') >= 20 then
    raise exception 'That''s a lot of reports for one day. Try again tomorrow.';
  end if;
  insert into private.reports (kind, reporter, reported_user, league_id, text_seen)
    values (v_kind, v_user, v_target, p_league_id, v_text);
end $$;

create function public.block_player(p_league_id uuid, p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_member(p_league_id);
begin
  if p_user_id = v_user then raise exception 'You can''t block yourself'; end if;
  if not exists (select 1 from public.league_members where league_id = p_league_id and user_id = p_user_id) then
    raise exception 'That player has left the league';
  end if;
  insert into private.blocks (blocker, blocked) values (v_user, p_user_id) on conflict do nothing;
end $$;

create function public.unblock_player(p_user_id uuid) returns void
language sql security definer set search_path = '' as $$
  delete from private.blocks where blocker = private.require_user() and blocked = p_user_id
$$;

create function public.my_blocks() returns table (user_id uuid, display_name text)
language sql stable security definer set search_path = '' as $$
  select b.blocked, p.display_name from private.blocks b join public.profiles p on p.user_id = b.blocked
  where b.blocker = private.require_user() order by lower(p.display_name)
$$;

-- ---------------------------------------------------------------- admin page

-- One row for each reported name, with how many people reported it.
create function public.open_reports()
returns table (kind text, reported_user uuid, league_id uuid, text_seen text, current_text text, league_name text, reports int, first_reported timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_admin();
  return query
  select r.kind, r.reported_user, case when r.kind = 'league' then r.league_id end, max(r.text_seen),
    case when r.kind = 'league' then max(l.name) else max(p.display_name) end, max(l.name), count(*)::int, min(r.created_at)
  from private.reports r
  left join public.leagues l on l.id = r.league_id
  left join public.profiles p on p.user_id = r.reported_user
  where r.resolved_at is null
  group by r.kind, r.reported_user, case when r.kind = 'league' then r.league_id end
  order by min(r.created_at);
end $$;

-- dismiss: leave it. rename: give it a plain name. ban: rename, and take the player out of every league for good.
create function public.resolve_report(p_kind text, p_user_id uuid, p_league_id uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_league uuid;
begin
  perform private.require_admin();
  if p_action not in ('dismiss', 'rename', 'ban') then raise exception 'Unknown action'; end if;
  if p_action = 'ban' and exists (select 1 from private.admins where user_id = p_user_id) then
    raise exception 'Admins can''t be banned';
  end if;
  if p_action <> 'dismiss' and p_kind = 'league' then
    update public.leagues set name = 'League ' || code where id = p_league_id;
  end if;
  if (p_action = 'rename' and p_kind = 'player') or p_action = 'ban' then
    update public.profiles set display_name = 'Player ' || upper(substr(md5(user_id::text), 1, 5)) where user_id = p_user_id;
  end if;
  if p_action = 'ban' then
    insert into private.bans values (p_user_id) on conflict do nothing;
    for v_league in select league_id from public.league_members where user_id = p_user_id loop
      perform private.remove_from_league(v_league, p_user_id);
    end loop;
  end if;
  update private.reports set resolved_at = now()
    where resolved_at is null and reported_user = p_user_id
      and (p_action = 'ban' or (kind = p_kind and (p_kind = 'player' or league_id is not distinct from p_league_id)));
end $$;

revoke all on function private.is_clean(text), private.require_playing(uuid), private.shown_name(uuid, text), private.require_admin()
  from public, anon, authenticated;
revoke all on function public.report_name(uuid, uuid), public.block_player(uuid, uuid), public.unblock_player(uuid),
  public.my_blocks(), public.open_reports(), public.resolve_report(text, uuid, uuid, text) from public, anon;
grant execute on function public.report_name(uuid, uuid), public.block_player(uuid, uuid), public.unblock_player(uuid),
  public.my_blocks(), public.open_reports(), public.resolve_report(text, uuid, uuid, text) to authenticated;
