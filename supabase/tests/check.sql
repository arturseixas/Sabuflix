\set ON_ERROR_STOP 1
-- 4 pessoas
insert into auth.users values
 ('00000000-0000-0000-0000-00000000000a','a@x','{"name":"Ana"}'),
 ('00000000-0000-0000-0000-00000000000b','b@x','{"name":"Bia"}'),
 ('00000000-0000-0000-0000-00000000000c','c@x','{}'),
 ('00000000-0000-0000-0000-00000000000d','d@x','{"name":"  "}');
select id, display_name, audio_mode from public.profiles order by id;

-- Ana assiste e curte
set role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a', false);
insert into public.watch_progress (video_id, meta_id, type, position_ms, duration_ms, finished, meta) values
 ('tt_stalker','tt_stalker','movie', 9000000, 9600000, true, '{"name":"Stalker"}'),
 ('tt_solaris','tt_solaris','movie', 600000, 9000000, false, '{"name":"Solaris"}');
insert into public.ratings (meta_id, type, value) values ('tt_mirror','movie',1);
-- RLS: Ana não pode gravar em nome de outra pessoa
do $$ begin
  insert into public.my_list (user_id, meta_id, type) values ('00000000-0000-0000-0000-00000000000b','tt_x','movie');
  raise exception 'RLS falhou: gravou para outra pessoa';
exception when insufficient_privilege or check_violation then raise notice 'ok: RLS barrou gravação alheia';
end $$;

-- Bia: Stalker + Mirror + Andrei Rublev
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000b', false);
insert into public.watch_progress (video_id, meta_id, type, position_ms, duration_ms, finished, meta) values
 ('tt_stalker','tt_stalker','movie', 1, 1, true, '{"name":"Stalker"}'),
 ('tt_rublev','tt_rublev','movie', 1, 1, true, '{"name":"Andrei Rublev"}');
insert into public.my_list (meta_id, type, meta) values ('tt_mirror','movie','{"name":"O Espelho"}');
insert into public.ratings (meta_id, type, value) values ('tt_8half','movie',-1);
-- Bia não vê as linhas da Ana
select 'linhas visíveis para Bia', count(*) from public.watch_progress;

-- Caio: Stalker + Rublev + Mirror (curtiu)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000c', false);
insert into public.watch_progress (video_id, meta_id, type, position_ms, duration_ms, finished) values
 ('tt_stalker','tt_stalker','movie', 1, 1, true), ('tt_rublev','tt_rublev','movie', 1, 1, true);
insert into public.ratings (meta_id, type, value, meta) values ('tt_mirror','movie',1,'{"name":"O Espelho"}'), ('tt_8half','movie',-1,'{}');
-- Dani: só 8½ (curtiu)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000d', false);
insert into public.ratings (meta_id, type, value) values ('tt_8half','movie',1);

-- Colaborativo
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a', false);
select 'also_watched(stalker)' as q, meta_id, meta->>'name' nome, round(score::numeric,3) score, fans from public.also_watched('tt_stalker', 10);
select 'recommend_for_me(Ana)' as q, meta_id, meta->>'name' nome, round(score::numeric,3) score, fans from public.recommend_for_me(10);
-- anon pode o also_watched, não o recommend_for_me nem o _taste_signals
reset role; set role anon;
select 'anon also_watched', count(*) from public.also_watched('tt_stalker', 10);
do $$ begin perform public.recommend_for_me(5); raise exception 'anon chamou recommend_for_me'; exception when insufficient_privilege then raise notice 'ok: anon sem recommend_for_me'; end $$;
do $$ begin perform public._taste_signals(); raise exception 'anon chamou _taste_signals'; exception when insufficient_privilege then raise notice 'ok: _taste_signals fechado'; end $$;
reset role; set role authenticated;
do $$ begin perform public._taste_signals(); raise exception 'authenticated chamou _taste_signals'; exception when insufficient_privilege then raise notice 'ok: _taste_signals fechado p/ authenticated'; end $$;
-- Excluir conta da Dani
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000d', false);
select public.delete_my_account();
reset role;
select 'Dani existe?', count(*) from auth.users where id='00000000-0000-0000-0000-00000000000d';
select 'avaliações da Dani', count(*) from public.ratings where user_id='00000000-0000-0000-0000-00000000000d';
