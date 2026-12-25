-- Players, picks and private leagues.
-- Tables are closed to the app. Everything goes through the functions below, which check who is asking.

create table public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null check (display_name = btrim(display_name) and char_length(display_name) between 2 and 24)
);

create table public.leagues (
  id uuid primary key default gen_random_uuid(),
  name text not null check (name = btrim(name) and char_length(name) between 2 and 32),
  code text not null unique check (code ~ '^[A-HJ-NP-Z2-9]{6}$'),
  circuit text not null check (circuit in ('dci', 'wgi')),
  season int not null,
  owner_id uuid not null references public.profiles (user_id) on delete restrict
);
create index leagues_owner on public.leagues (owner_id);

create table public.league_members (
  league_id uuid not null references public.leagues (id) on delete cascade,
  user_id uuid not null references public.profiles (user_id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (league_id, user_id)
);
create index league_members_user on public.league_members (user_id);

create table public.picks (
  user_id uuid not null references auth.users (id) on delete cascade,
  contest_id uuid not null references public.contests (id) on delete cascade,
  ranking uuid[] not null check (cardinality(ranking) between 1 and 5),
  scores jsonb not null default '{}',
  updated_at timestamptz not null default now(),
  primary key (user_id, contest_id)
);
create index picks_contest on public.picks (contest_id);

alter table public.profiles enable row level security;
alter table public.leagues enable row level security;
alter table public.league_members enable row level security;
alter table public.picks enable row level security;
revoke all on public.profiles, public.leagues, public.league_members, public.picks from anon, authenticated;

-- ---------------------------------------------------------------- helpers

create function private.require_user() returns uuid
language plpgsql stable set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  return auth.uid();
end $$;

create function private.require_member(p_league uuid) returns uuid
language plpgsql stable set search_path = '' as $$
declare v_user uuid := private.require_user();
begin
  if not exists (select 1 from public.league_members where league_id = p_league and user_id = v_user) then
    raise exception 'You''re not in this league' using errcode = '42501';
  end if;
  return v_user;
end $$;

-- Hidden until picks lock, so nobody can copy.
create function private.is_locked(p_contest uuid) returns boolean
language sql stable set search_path = '' as $$
  select c.locks_at <= now() or exists (select 1 from public.entries n where n.contest_id = c.id and n.score is not null)
  from public.contests c where c.id = p_contest
$$;

-- The same rules as Scoring.swift. Change both together; the tests compare them.
create function private.pick_points(p_users uuid[], p_contests uuid[])
returns table (user_id uuid, contest_id uuid, points int, maximum int, tiebreaker numeric)
language sql stable set search_path = '' as $$
  with standings as (
    select n.contest_id, n.ensemble_id, n.score,
           rank() over (partition by n.contest_id order by n.score desc) as place,
           count(*) over (partition by n.contest_id, n.score) as tied,
           max(n.score) over (partition by n.contest_id) as winning
    from public.entries n where n.contest_id = any (p_contests) and n.score is not null
  ), sizes as (
    select n.contest_id, least(5, count(*))::int as picks, max(n.score) as winning
    from public.entries n where n.contest_id = any (p_contests)
    group by n.contest_id having count(n.score) > 0
  ), lines as (
    select p.user_id, p.contest_id, r.spot,
           (p.scores ->> r.ensemble_id::text)::numeric as guess, s.place, s.tied, s.score
    from public.picks p
    join sizes z on z.contest_id = p.contest_id
    cross join lateral unnest(p.ranking) with ordinality r (ensemble_id, spot)
    left join standings s on s.contest_id = p.contest_id and s.ensemble_id = r.ensemble_id
    where p.user_id = any (p_users) and r.spot <= z.picks
  )
  select l.user_id, l.contest_id,
    sum(case when l.place is null then 0
             when l.spot between l.place and l.place + l.tied - 1 then 10 + case when l.spot = 1 then 5 else 0 end
             when l.spot = l.place - 1 or l.spot = l.place + l.tied then 5
             else 0 end
      + case when l.score is null or l.guess is null then 0
             when abs(l.guess - l.score) <= 0.5 then 5
             when abs(l.guess - l.score) <= 1 then 3
             when abs(l.guess - l.score) <= 2 then 1
             else 0 end)::int,
    z.picks * 15 + 5,
    max(abs(l.guess - z.winning)) filter (where l.spot = 1)
  from lines l join sizes z on z.contest_id = l.contest_id
  group by l.user_id, l.contest_id, z.picks
$$;

create function private.season_board(p_league uuid)
returns table (user_id uuid, points int, gold int, silver int, bronze int, place int)
language sql stable set search_path = '' as $$
  with members as (select m.user_id from public.league_members m where m.league_id = p_league),
  contests as (
    select c.id from public.contests c join public.events e on e.id = c.event_id
    join public.leagues l on l.id = p_league
    where e.published and e.circuit = l.circuit and extract(year from e.starts_at at time zone e.time_zone) = l.season
  ), scored as (
    select * from private.pick_points(array(select m.user_id from members m), array(select id from contests))
  )
  select m.user_id, coalesce(sum(s.points), 0)::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 8))::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 6 and s.points * 10 < s.maximum * 8))::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 4 and s.points * 10 < s.maximum * 6))::int,
    (rank() over (order by coalesce(sum(s.points), 0) desc))::int
  from members m left join scored s on s.user_id = m.user_id group by m.user_id
$$;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.is_admin() to authenticated;

-- ---------------------------------------------------------------- account

create function public.my_profile() returns text
language sql stable security definer set search_path = '' as $$
  select display_name from public.profiles where user_id = private.require_user()
$$;

create function public.set_display_name(p_name text) returns text
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_name text := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
begin
  if v_name is null or char_length(v_name) not between 2 and 24 then raise exception 'Names are 2 to 24 characters'; end if;
  insert into public.profiles values (v_user, v_name)
  on conflict (user_id) do update set display_name = excluded.display_name;
  return v_name;
end $$;

-- ---------------------------------------------------------------- picks

create function public.my_picks() returns table (contest_id uuid, ranking uuid[], scores jsonb)
language sql stable security definer set search_path = '' as $$
  select p.contest_id, p.ranking, p.scores from public.picks p where p.user_id = private.require_user()
$$;

-- An empty ranking deletes the pick.
create function public.save_pick(p_contest_id uuid, p_ranking uuid[], p_scores jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_scores jsonb;
begin
  if not exists (select 1 from public.contests c join public.events e on e.id = c.event_id
                 where c.id = p_contest_id and e.published) then
    raise exception 'That contest isn''t available' using errcode = 'PT404';
  end if;
  if private.is_locked(p_contest_id) then raise exception 'Picks are locked' using errcode = 'PT409'; end if;
  if coalesce(cardinality(p_ranking), 0) = 0 then
    delete from public.picks where user_id = v_user and contest_id = p_contest_id;
    return;
  end if;
  if cardinality(p_ranking) > (select least(5, count(*)) from public.entries where contest_id = p_contest_id)
     or (select count(distinct r) from unnest(p_ranking) r) <> cardinality(p_ranking)
     or exists (select 1 from unnest(p_ranking) r where not exists (
          select 1 from public.entries where contest_id = p_contest_id and ensemble_id = r)) then
    raise exception 'The lineup changed. Refresh and check your picks.' using errcode = 'PT422';
  end if;
  -- Keep only real numbers from 0 to 100, for groups that were picked.
  select coalesce(jsonb_object_agg(s.key, s.value), '{}') into v_scores
  from jsonb_each(coalesce(p_scores, '{}')) s
  where s.key in (select r::text from unnest(p_ranking) r)
    and case when jsonb_typeof(s.value) = 'number' then (s.value #>> '{}')::numeric between 0 and 100 else false end;
  insert into public.picks (user_id, contest_id, ranking, scores) values (v_user, p_contest_id, p_ranking, v_scores)
  on conflict (user_id, contest_id) do update
    set ranking = excluded.ranking, scores = excluded.scores, updated_at = now();
end $$;

-- ---------------------------------------------------------------- leagues

create function public.my_leagues()
returns table (id uuid, name text, code text, circuit text, season int, is_owner boolean, members int, place int, points int)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.code, l.circuit, l.season, l.owner_id = m.user_id,
    (select count(*) from public.league_members x where x.league_id = l.id)::int, b.place, b.points
  from public.league_members m
  join public.leagues l on l.id = m.league_id
  cross join lateral (select * from private.season_board(l.id) sb where sb.user_id = m.user_id) b
  where m.user_id = private.require_user()
  order by m.joined_at
$$;

create function public.create_league(p_name text, p_circuit text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := private.require_user(); v_id uuid; v_code text; v_season int;
  v_name text := btrim(regexp_replace(p_name, '\s+', ' ', 'g'));
  letters constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  perform 1 from public.profiles where user_id = v_user for update;
  if not found then raise exception 'Choose your name first'; end if;
  if v_name is null or char_length(v_name) not between 2 and 32 then raise exception 'League names are 2 to 32 characters'; end if;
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

create function public.join_league(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_id uuid;
begin
  perform 1 from public.profiles where user_id = v_user for update;
  if not found then raise exception 'Choose your name first'; end if;
  select id into v_id from public.leagues where code = upper(regexp_replace(p_code, '[^A-Za-z0-9]', '', 'g')) for update;
  if v_id is null then raise exception 'No league has that code'; end if;
  if exists (select 1 from public.league_members where league_id = v_id and user_id = v_user) then return v_id; end if;
  if (select count(*) from public.league_members where league_id = v_id) >= 100 then raise exception 'That league is full'; end if;
  if (select count(*) from public.league_members where user_id = v_user) >= 20 then
    raise exception 'You can be in up to 20 leagues';
  end if;
  insert into public.league_members (league_id, user_id) values (v_id, v_user);
  return v_id;
end $$;

-- Hands an owner's league to its longest-standing member, or deletes it when nobody is left.
create function private.remove_from_league(p_league uuid, p_user uuid) returns void
language plpgsql set search_path = '' as $$
declare v_owner uuid; v_next uuid;
begin
  select owner_id into v_owner from public.leagues where id = p_league for update;
  delete from public.league_members where league_id = p_league and user_id = p_user;
  if v_owner = p_user then
    select user_id into v_next from public.league_members where league_id = p_league order by joined_at, user_id limit 1;
    if v_next is null then delete from public.leagues where id = p_league;
    else update public.leagues set owner_id = v_next where id = p_league; end if;
  end if;
end $$;

create function public.leave_league(p_league_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.remove_from_league(p_league_id, private.require_member(p_league_id));
end $$;

-- A new code keeps the removed player from walking straight back in.
create function public.remove_member(p_league_id uuid, p_user_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_member(p_league_id); v_code text;
  letters constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  if not exists (select 1 from public.leagues where id = p_league_id and owner_id = v_user) then
    raise exception 'Only the league owner can remove players' using errcode = '42501';
  end if;
  if p_user_id = v_user then raise exception 'Leave the league instead'; end if;
  delete from public.league_members where league_id = p_league_id and user_id = p_user_id;
  if not found then return; end if;
  loop
    select string_agg(substr(letters, 1 + get_byte(extensions.gen_random_bytes(1), 0) % 32, 1), '') into v_code
      from generate_series(1, 6);
    exit when not exists (select 1 from public.leagues where code = v_code);
  end loop;
  update public.leagues set code = v_code where id = p_league_id;
end $$;

create function public.season_leaderboard(p_league_id uuid)
returns table (user_id uuid, display_name text, is_me boolean, place int, points int, gold int, silver int, bronze int)
language sql stable security definer set search_path = '' as $$
  select b.user_id, p.display_name, b.user_id = private.require_member(p_league_id), b.place, b.points, b.gold, b.silver, b.bronze
  from private.season_board(p_league_id) b join public.profiles p on p.user_id = b.user_id
  order by b.place, lower(p.display_name)
$$;

-- Everyone's picks for one contest. Before the lock it shows only who has picked, not what.
create function public.contest_leaderboard(p_league_id uuid, p_contest_id uuid)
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
  select m.user_id, f.display_name, m.user_id = v_user, p.user_id is not null,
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

-- Removes the account and everything tied to it.
create function public.delete_account() returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_league uuid;
begin
  if exists (select 1 from private.admins where user_id = v_user) then
    raise exception 'Admin accounts can''t be deleted from the app';
  end if;
  for v_league in select league_id from public.league_members where user_id = v_user loop
    perform private.remove_from_league(v_league, v_user);
  end loop;
  delete from auth.users where id = v_user;
end $$;

revoke all on function public.my_profile(), public.set_display_name(text), public.my_picks(),
  public.save_pick(uuid, uuid[], jsonb), public.my_leagues(), public.create_league(text, text), public.join_league(text),
  public.leave_league(uuid), public.remove_member(uuid, uuid), public.season_leaderboard(uuid),
  public.contest_leaderboard(uuid, uuid), public.delete_account() from public, anon;
grant execute on function public.my_profile(), public.set_display_name(text), public.my_picks(),
  public.save_pick(uuid, uuid[], jsonb), public.my_leagues(), public.create_league(text, text), public.join_league(text),
  public.leave_league(uuid), public.remove_member(uuid, uuid), public.season_leaderboard(uuid),
  public.contest_leaderboard(uuid, uuid), public.delete_account() to authenticated;
revoke all on function private.remove_from_league(uuid, uuid) from public, anon, authenticated;
