-- False when only an event's date is known. The app then says the time isn't announced.
alter table public.events add column time_confirmed boolean not null default true;
