-- A league's result for each competition: points from all of its scored classes together.
-- Only players who made picks for the competition are placed.
create function public.show_results(p_league_id uuid)
returns table (event_id uuid, user_id uuid, display_name text, is_me boolean, place int, points int, maximum int)
language sql stable security definer set search_path = '' as $$
  with me as (select private.require_member(p_league_id) as id),
  contests as (
    select c.id, c.event_id from public.contests c join public.events e on e.id = c.event_id
    join public.leagues l on l.id = p_league_id
    where e.published and e.circuit = l.circuit and extract(year from e.starts_at at time zone e.time_zone) = l.season
  ), available as (
    -- The most anyone could have earned, counting classes a player skipped.
    select x.event_id, sum(x.picks * 15 + 5)::int as maximum
    from (select c.event_id, least(5, count(*)) as picks from contests c join public.entries n on n.contest_id = c.id
          group by c.event_id, c.id having count(n.score) > 0) x
    group by x.event_id
  ), totals as (
    select c.event_id, s.user_id, sum(s.points)::int as points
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
revoke all on function public.show_results(uuid) from public, anon;
grant execute on function public.show_results(uuid) to authenticated;
