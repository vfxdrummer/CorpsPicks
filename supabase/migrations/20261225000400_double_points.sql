-- Championship events can count double in season standings and competition results.
-- Contest scores and medals are unchanged.
alter table public.events add column points_multiplier int not null default 1 check (points_multiplier in (1, 2));

create or replace function private.season_board(p_league uuid)
returns table (user_id uuid, points int, gold int, silver int, bronze int, place int)
language sql stable set search_path = '' as $$
  with members as (select m.user_id from public.league_members m where m.league_id = p_league),
  contests as (
    select c.id, e.points_multiplier from public.contests c join public.events e on e.id = c.event_id
    join public.leagues l on l.id = p_league
    where e.published and e.circuit = l.circuit and extract(year from e.starts_at at time zone e.time_zone) = l.season
  ), scored as (
    select s.*, c.points_multiplier
    from private.pick_points(array(select m.user_id from members m), array(select id from contests)) s
    join contests c on c.id = s.contest_id
  )
  select m.user_id, coalesce(sum(s.points * s.points_multiplier), 0)::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 8))::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 6 and s.points * 10 < s.maximum * 8))::int,
    (count(*) filter (where s.points * 10 >= s.maximum * 4 and s.points * 10 < s.maximum * 6))::int,
    (rank() over (order by coalesce(sum(s.points * s.points_multiplier), 0) desc))::int
  from members m left join scored s on s.user_id = m.user_id group by m.user_id
$$;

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
  select t.event_id, t.user_id, p.display_name, t.user_id = me.id,
    (rank() over (partition by t.event_id order by t.points desc))::int, t.points, a.maximum
  from me cross join totals t
  join available a on a.event_id = t.event_id
  join public.profiles p on p.user_id = t.user_id
  order by t.event_id, t.points desc, lower(p.display_name)
$$;
