-- Sabuflix: contas, sincronização e recomendação.
--
-- Cada pessoa só vê as próprias linhas (RLS). As funções de recomendação
-- colaborativa ("quem viu X também viu") juntam o gosto de todos, mas só
-- devolvem títulos que pelo menos 2 pessoas diferentes têm em comum, nunca
-- quem são nem o histórico de alguém.

-- ------------------------------------------------------------------ perfis

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (display_name is null or char_length(display_name) between 1 and 40),
  audio_mode text not null default 'legendado' check (audio_mode in ('legendado', 'dublado')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "perfil: ver o próprio" on public.profiles;
create policy "perfil: ver o próprio" on public.profiles
  for select to authenticated using (id = (select auth.uid()));
drop policy if exists "perfil: mudar o próprio" on public.profiles;
create policy "perfil: mudar o próprio" on public.profiles
  for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
drop policy if exists "perfil: criar o próprio" on public.profiles;
create policy "perfil: criar o próprio" on public.profiles
  for insert to authenticated with check (id = (select auth.uid()));

-- Cria o perfil junto com a conta, com o nome informado no cadastro.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, nullif(left(trim(new.raw_user_meta_data ->> 'name'), 40), ''))
  on conflict (id) do nothing;
  return new;
end;
$$;

revoke all on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ------------------------------------------------------------------ dados por usuário

-- Minha Lista.
create table if not exists public.my_list (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  meta_id text not null check (char_length(meta_id) between 1 and 64),
  type text not null check (type in ('movie', 'series')),
  meta jsonb not null default '{}'::jsonb,
  added_at timestamptz not null default now(),
  primary key (user_id, meta_id)
);

-- O que foi assistido (filme ou episódio), até onde, e se terminou.
create table if not exists public.watch_progress (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  video_id text not null check (char_length(video_id) between 1 and 80),
  meta_id text not null check (char_length(meta_id) between 1 and 64),
  type text not null check (type in ('movie', 'series')),
  position_ms bigint not null default 0 check (position_ms >= 0),
  duration_ms bigint not null default 0 check (duration_ms >= 0),
  finished boolean not null default false,
  meta jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, video_id)
);

-- Gostei (1) / não gostei (-1).
create table if not exists public.ratings (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  meta_id text not null check (char_length(meta_id) between 1 and 64),
  type text not null check (type in ('movie', 'series')),
  value smallint not null check (value in (-1, 1)),
  meta jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, meta_id)
);

create index if not exists my_list_meta_idx on public.my_list (meta_id);
create index if not exists watch_progress_meta_idx on public.watch_progress (meta_id);
create index if not exists ratings_meta_idx on public.ratings (meta_id);

do $$
declare t text;
begin
  foreach t in array array['my_list', 'watch_progress', 'ratings'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "dono: ver" on public.%I', t);
    execute format('create policy "dono: ver" on public.%I for select to authenticated using (user_id = (select auth.uid()))', t);
    execute format('drop policy if exists "dono: criar" on public.%I', t);
    execute format('create policy "dono: criar" on public.%I for insert to authenticated with check (user_id = (select auth.uid()))', t);
    execute format('drop policy if exists "dono: mudar" on public.%I', t);
    execute format('create policy "dono: mudar" on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    execute format('drop policy if exists "dono: apagar" on public.%I', t);
    execute format('create policy "dono: apagar" on public.%I for delete to authenticated using (user_id = (select auth.uid()))', t);
  end loop;
end $$;

-- ------------------------------------------------------------------ recomendação colaborativa

-- Quanto cada pessoa gosta de cada título, juntando os sinais:
--   assistiu 20%+ ou terminou: 1.0  · começou e parou cedo: 0.2
--   está na lista: 0.5  · gostou: 1.0  · não gostou: -1.5
-- (interno; só as funções abaixo leem)
create or replace function public._taste_signals()
returns table (user_id uuid, meta_id text, type text, meta jsonb, weight real)
language sql
stable
security definer
set search_path = ''
as $$
  select s.user_id, s.meta_id, max(s.type), (array_agg(s.meta order by s.meta = '{}'::jsonb))[1], sum(s.w)::real
  from (
    select user_id, meta_id, type, meta,
      case when finished or (duration_ms > 0 and position_ms::float / duration_ms >= 0.2) then 1.0 else 0.2 end as w
    from public.watch_progress
    union all
    select user_id, meta_id, type, meta, 0.5 from public.my_list
    union all
    select user_id, meta_id, type, meta, case when value = 1 then 1.0 else -1.5 end from public.ratings
  ) s
  group by s.user_id, s.meta_id;
$$;

revoke all on function public._taste_signals() from public, anon, authenticated;

-- "Quem viu X também viu": títulos que os fãs de X também curtem, normalizado
-- pela popularidade (tipo cosseno), para não recomendar só o que todo mundo vê.
create or replace function public.also_watched(p_meta_id text, p_limit int default 20)
returns table (meta_id text, type text, meta jsonb, score real, fans bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with signals as (select * from public._taste_signals() where weight > 0.4),
  fans as (select user_id from signals where meta_id = p_meta_id),
  pop as (select meta_id, count(*) as n from signals group by meta_id),
  co as (
    select s.meta_id, max(s.type) as type, (array_agg(s.meta order by s.meta = '{}'::jsonb))[1] as meta,
      sum(s.weight) as w, count(distinct s.user_id) as fans
    from signals s join fans f on f.user_id = s.user_id
    where s.meta_id <> p_meta_id
    group by s.meta_id
  )
  select co.meta_id, co.type, co.meta,
    (co.w / sqrt(pop.n * greatest((select count(*) from fans), 1)))::real as score,
    co.fans
  from co join pop on pop.meta_id = co.meta_id
  where co.fans >= 2
  order by score desc, co.fans desc
  limit least(greatest(p_limit, 1), 50);
$$;

-- "Para você" colaborativo: títulos curtidos por quem tem gosto parecido com o
-- seu (item a item, somando a semelhança com tudo que você curtiu).
create or replace function public.recommend_for_me(p_limit int default 40)
returns table (meta_id text, type text, meta jsonb, score real, fans bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with signals as (select * from public._taste_signals()),
  me as (select meta_id, weight from signals where user_id = auth.uid()),
  liked as (select meta_id from me where weight > 0.4),
  neighbors as (
    select s.user_id, sum(s.weight) as overlap
    from signals s join liked l on l.meta_id = s.meta_id
    where s.user_id <> auth.uid() and s.weight > 0.4
    group by s.user_id
  ),
  pop as (select meta_id, count(*) as n from signals where weight > 0.4 group by meta_id),
  cand as (
    select s.meta_id, max(s.type) as type, (array_agg(s.meta order by s.meta = '{}'::jsonb))[1] as meta,
      sum(s.weight * sqrt(n.overlap)) as w, count(distinct s.user_id) as fans
    from signals s join neighbors n on n.user_id = s.user_id
    where s.weight > 0.4 and not exists (select 1 from me where me.meta_id = s.meta_id)
    group by s.meta_id
  )
  select cand.meta_id, cand.type, cand.meta, (cand.w / sqrt(pop.n))::real as score, cand.fans
  from cand join pop on pop.meta_id = cand.meta_id
  where cand.fans >= 2 and auth.uid() is not null
  order by score desc
  limit least(greatest(p_limit, 1), 100);
$$;

-- O Supabase dá EXECUTE a anon/authenticated em toda função nova: tirar de todos e dar só a quem pode.
revoke all on function public.also_watched(text, int) from public, anon, authenticated;
revoke all on function public.recommend_for_me(int) from public, anon, authenticated;
grant execute on function public.also_watched(text, int) to anon, authenticated;
grant execute on function public.recommend_for_me(int) to authenticated;

-- ------------------------------------------------------------------ excluir conta

-- A pessoa apaga a própria conta pelo app (tudo dela some em cascata).
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'não autenticado';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public, anon, authenticated;
grant execute on function public.delete_my_account() to authenticated;
