-- Corps Picks: events, lineups and scores.
-- Anyone can read published events. Only people in private.admins can change anything.

create schema if not exists private;

create table private.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

create function private.is_admin() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from private.admins where user_id = (select auth.uid())) $$;

revoke all on function private.is_admin() from public;
grant usage on schema private to authenticated;
grant execute on function private.is_admin() to authenticated;

create table public.ensembles (
  id uuid primary key default gen_random_uuid(),
  circuit text not null check (circuit in ('dci', 'wgi')),
  name text not null check (name = btrim(name) and name <> ''),
  hometown text not null default '' check (hometown = btrim(hometown))
);
create unique index ensembles_identity on public.ensembles (circuit, lower(name), lower(hometown));

create table public.events (
  id uuid primary key default gen_random_uuid(),
  circuit text not null check (circuit in ('dci', 'wgi')),
  name text not null check (btrim(name) <> ''),
  city text not null default '',
  time_zone text not null,
  starts_at timestamptz not null,
  published boolean not null default false
);
create index events_starts_at on public.events (starts_at);

create table public.contests (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  name text not null check (btrim(name) <> ''),
  locks_at timestamptz not null,
  position int not null default 0
);
create index contests_event on public.contests (event_id);

-- One ensemble in one contest. A null score means scores aren't out, or it didn't perform.
create table public.entries (
  contest_id uuid not null references public.contests (id) on delete cascade,
  ensemble_id uuid not null references public.ensembles (id),
  position int not null default 0,
  score numeric(6, 3) check (score between 0 and 100),
  primary key (contest_id, ensemble_id)
);
create index entries_ensemble on public.entries (ensemble_id);

alter table private.admins enable row level security;
alter table public.ensembles enable row level security;
alter table public.events enable row level security;
alter table public.contests enable row level security;
alter table public.entries enable row level security;

revoke all on public.ensembles, public.events, public.contests, public.entries from anon, authenticated;
grant select on public.ensembles, public.events, public.contests, public.entries to anon, authenticated;
grant insert, update, delete on public.ensembles, public.events, public.contests, public.entries to authenticated;

create policy "read published" on public.events for select to anon, authenticated
  using (published);
create policy "read published" on public.contests for select to anon, authenticated
  using (exists (select 1 from public.events e where e.id = event_id and e.published));
create policy "read published" on public.entries for select to anon, authenticated
  using (exists (select 1 from public.contests c join public.events e on e.id = c.event_id
                 where c.id = contest_id and e.published));
create policy "read published" on public.ensembles for select to anon, authenticated
  using (exists (select 1 from public.entries n join public.contests c on c.id = n.contest_id
                 join public.events e on e.id = c.event_id
                 where n.ensemble_id = ensembles.id and e.published));

create policy "admin" on public.events for all to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "admin" on public.contests for all to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "admin" on public.entries for all to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));
create policy "admin" on public.ensembles for all to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));

-- Saves an event with its classes and lineups in one step, so the app never sees half an edit.
-- IDs and existing scores are kept, because saved picks refer to those IDs.
-- Times arrive as local time at the venue.
create function public.save_event(payload jsonb) returns uuid
language plpgsql security invoker set search_path = ''
as $$
declare
  v_event uuid := coalesce((payload ->> 'id')::uuid, gen_random_uuid());
  v_zone text := payload ->> 'time_zone';
  v_circuit text := payload ->> 'circuit';
  v_contest uuid;
  v_contests uuid[] := '{}';
  v_ensemble uuid;
  v_ensembles uuid[];
  v_found uuid[];
  v_name text;
  v_town text;
  c jsonb;
  l jsonb;
begin
  if not private.is_admin() then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;

  insert into public.events (id, circuit, name, city, time_zone, starts_at, published)
  values (v_event, v_circuit, btrim(payload ->> 'name'), btrim(coalesce(payload ->> 'city', '')), v_zone,
          (payload ->> 'starts_local')::timestamp at time zone v_zone,
          coalesce((payload ->> 'published')::boolean, false))
  on conflict (id) do update set
    circuit = excluded.circuit, name = excluded.name, city = excluded.city,
    time_zone = excluded.time_zone, starts_at = excluded.starts_at, published = excluded.published;

  for c in select value from jsonb_array_elements(payload -> 'contests') loop
    v_contest := coalesce((c ->> 'id')::uuid, gen_random_uuid());
    v_contests := v_contests || v_contest;
    v_ensembles := '{}';

    insert into public.contests (id, event_id, name, locks_at, position)
    values (v_contest, v_event, btrim(c ->> 'name'),
            (c ->> 'locks_local')::timestamp at time zone v_zone, cardinality(v_contests))
    on conflict (id) do update set
      name = excluded.name, locks_at = excluded.locks_at, position = excluded.position
      where contests.event_id = v_event;
    if not found then raise exception 'That class belongs to another event'; end if;

    for l in select value from jsonb_array_elements(c -> 'lineup') loop
      v_name := btrim(l ->> 'name');
      v_town := btrim(coalesce(l ->> 'hometown', ''));

      -- 1. The same name and hometown.
      select array_agg(e.id) into v_found from public.ensembles e
        where e.circuit = v_circuit and lower(e.name) = lower(v_name) and lower(e.hometown) = lower(v_town);
      -- 2. Same name already in this class: the hometown was corrected.
      if v_found is null and v_town <> '' then
        select array_agg(e.id) into v_found from public.ensembles e
          join public.entries n on n.ensemble_id = e.id
          where n.contest_id = v_contest and e.circuit = v_circuit and lower(e.name) = lower(v_name);
        if cardinality(v_found) = 1 then
          update public.ensembles set hometown = v_town where id = v_found[1];
        end if;
      end if;
      -- 3. No hometown typed: use the name if only one ensemble has it.
      if v_found is null and v_town = '' then
        select array_agg(e.id) into v_found from public.ensembles e
          where e.circuit = v_circuit and lower(e.name) = lower(v_name);
      end if;

      if cardinality(v_found) = 1 then
        v_ensemble := v_found[1];
      elsif v_town = '' and v_found is not null then
        raise exception 'More than one ensemble is named "%". Add its hometown.', v_name;
      else
        insert into public.ensembles (circuit, name, hometown)
        values (v_circuit, v_name, v_town) returning id into v_ensemble;
      end if;

      if v_ensemble = any (v_ensembles) then
        raise exception '"%" is listed twice in %', v_name, c ->> 'name';
      end if;
      v_ensembles := v_ensembles || v_ensemble;

      insert into public.entries (contest_id, ensemble_id, position)
      values (v_contest, v_ensemble, cardinality(v_ensembles))
      on conflict (contest_id, ensemble_id) do update set position = excluded.position;
    end loop;

    delete from public.entries where contest_id = v_contest and ensemble_id <> all (v_ensembles);
  end loop;

  delete from public.contests where event_id = v_event and id <> all (v_contests);
  return v_event;
end $$;

-- Replaces every score in a contest at once. Ensembles left out are cleared.
create function public.save_scores(p_contest_id uuid, p_scores jsonb) returns void
language plpgsql security invoker set search_path = ''
as $$
begin
  if not private.is_admin() then
    raise exception 'Only an admin can do this' using errcode = '42501';
  end if;
  if exists (select 1 from jsonb_object_keys(p_scores) k where not exists (
      select 1 from public.entries where contest_id = p_contest_id and ensemble_id = k::uuid)) then
    raise exception 'The lineup changed. Reload and try again.';
  end if;
  update public.entries set score = (p_scores ->> ensemble_id::text)::numeric
  where contest_id = p_contest_id;
end $$;

revoke all on function public.save_event(jsonb), public.save_scores(uuid, jsonb) from public, anon;
grant execute on function public.save_event(jsonb), public.save_scores(uuid, jsonb) to authenticated;
