-- MDL · servidor do grupo (ranking e feed). Cole no Supabase: SQL Editor → New query → Run.
-- Também ative: Authentication → Sign In / Providers → "Allow anonymous sign-ins".

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  color text not null default '#4ABF6B',
  updated_at timestamptz not null default now()
);

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  name text not null check (char_length(name) between 1 and 40),
  created_by uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  group_id uuid references public.groups on delete cascade,
  user_id uuid references auth.users on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

-- Pontos por pessoa e dia (0 a 100). O app calcula; aqui só guarda.
create table if not exists public.scores (
  group_id uuid references public.groups on delete cascade,
  user_id uuid references auth.users on delete cascade,
  day date not null,
  points int not null check (points between 0 and 100),
  possible int not null check (possible between 0 and 100),
  updated_at timestamptz not null default now(),
  primary key (group_id, user_id, day)
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  caption text not null default '' check (char_length(caption) <= 500),
  image_path text not null,
  created_at timestamptz not null default now()
);
create index if not exists posts_group_created on public.posts (group_id, created_at desc);

create or replace function public.is_member(g uuid) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from members where group_id = g and user_id = auth.uid());
$$;

-- Cria um grupo com código de 6 caracteres e entra nele.
create or replace function public.create_group(group_name text) returns public.groups
language plpgsql security definer set search_path = public as $$
declare g groups; c text;
begin
  loop
    c := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    exit when not exists (select 1 from groups where code = c);
  end loop;
  insert into groups (code, name, created_by) values (c, group_name, auth.uid()) returning * into g;
  insert into members (group_id, user_id) values (g.id, auth.uid());
  return g;
end $$;

-- Entra num grupo pelo código.
create or replace function public.join_group(group_code text) returns public.groups
language plpgsql security definer set search_path = public as $$
declare g groups;
begin
  select * into g from groups where code = upper(trim(group_code));
  if g.id is null then raise exception 'Código não encontrado'; end if;
  insert into members (group_id, user_id) values (g.id, auth.uid()) on conflict do nothing;
  return g;
end $$;

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.members enable row level security;
alter table public.scores enable row level security;
alter table public.posts enable row level security;

drop policy if exists "perfil próprio" on public.profiles;
create policy "perfil próprio" on public.profiles for all using (id = auth.uid()) with check (id = auth.uid());
drop policy if exists "perfis do grupo" on public.profiles;
create policy "perfis do grupo" on public.profiles for select using (
  exists (select 1 from members a join members b on a.group_id = b.group_id where a.user_id = auth.uid() and b.user_id = profiles.id));

drop policy if exists "grupos onde participa" on public.groups;
create policy "grupos onde participa" on public.groups for select using (public.is_member(id));

drop policy if exists "membros do grupo" on public.members;
create policy "membros do grupo" on public.members for select using (public.is_member(group_id));
drop policy if exists "sair do grupo" on public.members;
create policy "sair do grupo" on public.members for delete using (user_id = auth.uid());

drop policy if exists "pontos do grupo" on public.scores;
create policy "pontos do grupo" on public.scores for select using (public.is_member(group_id));
drop policy if exists "meus pontos" on public.scores;
create policy "meus pontos" on public.scores for insert with check (user_id = auth.uid() and public.is_member(group_id));
drop policy if exists "atualizar meus pontos" on public.scores;
create policy "atualizar meus pontos" on public.scores for update using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "feed do grupo" on public.posts;
create policy "feed do grupo" on public.posts for select using (public.is_member(group_id));
drop policy if exists "postar no grupo" on public.posts;
create policy "postar no grupo" on public.posts for insert with check (user_id = auth.uid() and public.is_member(group_id));
drop policy if exists "apagar meu post" on public.posts;
create policy "apagar meu post" on public.posts for delete using (user_id = auth.uid());

-- Fotos do feed: bucket privado, pasta = id do grupo.
insert into storage.buckets (id, name, public) values ('feed', 'feed', false) on conflict (id) do nothing;
drop policy if exists "ver fotos do grupo" on storage.objects;
create policy "ver fotos do grupo" on storage.objects for select using (
  bucket_id = 'feed' and public.is_member(((storage.foldername(name))[1])::uuid));
drop policy if exists "enviar fotos ao grupo" on storage.objects;
create policy "enviar fotos ao grupo" on storage.objects for insert with check (
  bucket_id = 'feed' and public.is_member(((storage.foldername(name))[1])::uuid));
drop policy if exists "apagar minhas fotos" on storage.objects;
create policy "apagar minhas fotos" on storage.objects for delete using (bucket_id = 'feed' and owner = auth.uid());

-- Uso da IA (ponte para o Gemini): limite por pessoa por dia.
create table if not exists public.ai_usage (
  user_id uuid references auth.users on delete cascade,
  day date not null default current_date,
  count int not null default 0,
  primary key (user_id, day)
);
alter table public.ai_usage enable row level security;
create or replace function public.ai_take_quota(max_per_day int) returns boolean
language plpgsql security definer set search_path = public as $$
declare c int;
begin
  if auth.uid() is null then return false; end if;
  insert into ai_usage (user_id, day, count) values (auth.uid(), current_date, 1)
  on conflict (user_id, day) do update set count = ai_usage.count + 1 returning count into c;
  return c <= least(max_per_day, 80);
end $$;

-- Perfil: foto, banner (imagem ou GIF, no bucket feed em <grupo>/perfil/) e status do dia.
alter table public.profiles add column if not exists avatar_path text;
alter table public.profiles add column if not exists banner_path text;
alter table public.profiles add column if not exists bio text check (bio is null or char_length(bio) <= 160);

create table if not exists public.daily_status (
  group_id uuid references public.groups on delete cascade,
  user_id uuid references auth.users on delete cascade,
  day date not null,
  points int not null default 0 check (points between 0 and 100),
  done text[] not null default '{}',
  workout text,
  updated_at timestamptz not null default now(),
  primary key (group_id, user_id, day)
);
alter table public.daily_status enable row level security;
drop policy if exists "status do grupo" on public.daily_status;
create policy "status do grupo" on public.daily_status for select using (public.is_member(group_id));
drop policy if exists "meu status" on public.daily_status;
create policy "meu status" on public.daily_status for insert with check (user_id = auth.uid() and public.is_member(group_id));
drop policy if exists "atualizar meu status" on public.daily_status;
create policy "atualizar meu status" on public.daily_status for update using (user_id = auth.uid()) with check (user_id = auth.uid());
-- Trocar a própria foto/banner (upsert no storage).
drop policy if exists "atualizar minhas fotos" on storage.objects;
create policy "atualizar minhas fotos" on storage.objects for update using (bucket_id = 'feed' and owner = auth.uid());

-- Treinos compartilhados no grupo: quem publica é o autor; os outros copiam para o app deles.
create table if not exists public.shared_plans (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups on delete cascade,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  days int not null default 5 check (days between 1 and 7),
  routines jsonb not null check (jsonb_typeof(routines) = 'array' and pg_column_size(routines) < 200000),
  created_at timestamptz not null default now()
);
create index if not exists shared_plans_group on public.shared_plans (group_id, created_at desc);
alter table public.shared_plans enable row level security;
drop policy if exists "treinos do grupo" on public.shared_plans;
create policy "treinos do grupo" on public.shared_plans for select using (public.is_member(group_id));
drop policy if exists "publicar meu treino" on public.shared_plans;
create policy "publicar meu treino" on public.shared_plans for insert with check (user_id = auth.uid() and public.is_member(group_id));
drop policy if exists "atualizar meu treino" on public.shared_plans;
create policy "atualizar meu treino" on public.shared_plans for update using (user_id = auth.uid()) with check (user_id = auth.uid() and public.is_member(group_id));
drop policy if exists "apagar meu treino" on public.shared_plans;
create policy "apagar meu treino" on public.shared_plans for delete using (user_id = auth.uid());

-- 1.0.11: perfis públicos (Descobrir), seguir, estrelas, convites de corrida, corrida ao vivo e notícias.
alter table public.profiles add column if not exists public boolean not null default true;
alter table public.profiles add column if not exists city text check (city is null or char_length(city) <= 60);
alter table public.profiles add column if not exists interests text[] not null default '{}';
drop policy if exists "perfis públicos" on public.profiles;
create policy "perfis públicos" on public.profiles for select using (public = true and auth.uid() is not null);

create table if not exists public.follows (
  follower uuid not null references auth.users on delete cascade,
  followee uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower, followee),
  check (follower <> followee)
);
alter table public.follows enable row level security;
drop policy if exists "ver quem segue" on public.follows;
create policy "ver quem segue" on public.follows for select using (auth.uid() is not null);
drop policy if exists "seguir" on public.follows;
create policy "seguir" on public.follows for insert with check (follower = auth.uid());
drop policy if exists "deixar de seguir" on public.follows;
create policy "deixar de seguir" on public.follows for delete using (follower = auth.uid());

-- Estrela: uma por pessoa por dia para cada perfil.
create table if not exists public.stars (
  giver uuid not null references auth.users on delete cascade,
  receiver uuid not null references auth.users on delete cascade,
  day date not null default current_date,
  primary key (giver, receiver, day),
  check (giver <> receiver)
);
alter table public.stars enable row level security;
drop policy if exists "ver estrelas" on public.stars;
create policy "ver estrelas" on public.stars for select using (auth.uid() is not null);
drop policy if exists "dar estrela" on public.stars;
create policy "dar estrela" on public.stars for insert with check (giver = auth.uid());

create or replace function public.is_friend(other uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from follows a join follows b on a.follower = b.followee and a.followee = b.follower
                 where a.follower = auth.uid() and a.followee = other)
      or exists (select 1 from members m1 join members m2 on m1.group_id = m2.group_id where m1.user_id = auth.uid() and m2.user_id = other);
$$;

create table if not exists public.run_invites (
  id uuid primary key default gen_random_uuid(),
  from_user uuid not null default auth.uid() references auth.users on delete cascade,
  to_user uuid not null references auth.users on delete cascade,
  start_at timestamptz not null,
  place text not null default '' check (char_length(place) <= 120),
  lat double precision,
  lon double precision,
  status text not null default 'pending' check (status in ('pending','accepted','declined','cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists run_invites_to on public.run_invites (to_user, start_at);
alter table public.run_invites enable row level security;
drop policy if exists "meus convites" on public.run_invites;
create policy "meus convites" on public.run_invites for select using (auth.uid() in (from_user, to_user));
drop policy if exists "convidar amigo" on public.run_invites;
create policy "convidar amigo" on public.run_invites for insert with check (from_user = auth.uid() and public.is_friend(to_user));
drop policy if exists "responder convite" on public.run_invites;
create policy "responder convite" on public.run_invites for update using (auth.uid() in (from_user, to_user)) with check (auth.uid() in (from_user, to_user));

-- Posição ao vivo durante a corrida (amigos e grupo veem).
create table if not exists public.live_runs (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  started_at timestamptz not null,
  updated_at timestamptz not null default now(),
  distance double precision not null default 0,
  elapsed double precision not null default 0,
  paused boolean not null default false,
  points jsonb not null default '[]' check (pg_column_size(points) < 300000)
);
alter table public.live_runs enable row level security;
drop policy if exists "corridas de amigos" on public.live_runs;
create policy "corridas de amigos" on public.live_runs for select using (user_id = auth.uid() or public.is_friend(user_id));
drop policy if exists "minha corrida" on public.live_runs;
create policy "minha corrida" on public.live_runs for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Fotos de perfil visíveis para quem está logado (Descobrir).
drop policy if exists "ver fotos de perfil" on storage.objects;
create policy "ver fotos de perfil" on storage.objects for select using (bucket_id = 'feed' and (storage.foldername(name))[2] = 'perfil' and auth.uid() is not null);

-- Notícias (preenchidas pela função news, cache de 2 h).
create table if not exists public.news (
  topic text primary key,
  items jsonb not null default '[]',
  fetched_at timestamptz not null default now()
);
alter table public.news enable row level security;
drop policy if exists "ler notícias" on public.news;
create policy "ler notícias" on public.news for select using (auth.uid() is not null);

-- Matérias resumidas (jornal no app), cache por link.
create table if not exists public.news_articles (url text primary key, body jsonb not null, created_at timestamptz not null default now());
alter table public.news_articles enable row level security;
delete from public.news;

-- 1.0.14: pontos extras (atividades fora da rotina) somam até 20 por dia.
alter table public.scores drop constraint if exists scores_points_check;
alter table public.scores add constraint scores_points_check check (points between 0 and 120);
alter table public.daily_status drop constraint if exists daily_status_points_check;
alter table public.daily_status add constraint daily_status_points_check check (points between 0 and 120);

-- 1.0.14: convites de corrida ou treino, com detalhe (distância/treino) e mensagem.
alter table public.run_invites add column if not exists kind text not null default 'run' check (kind in ('run','gym','activity'));
alter table public.run_invites add column if not exists detail text check (detail is null or char_length(detail) <= 120);
alter table public.run_invites add column if not exists message text check (message is null or char_length(message) <= 200);
-- Anti-spam: no máximo 10 convites por hora por pessoa.
create or replace function public.invite_rate_limit() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from run_invites where from_user = new.from_user and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'Muitos convites em pouco tempo. Tente mais tarde.';
  end if;
  return new;
end $$;
drop trigger if exists invite_rate_limit on public.run_invites;
create trigger invite_rate_limit before insert on public.run_invites for each row execute function public.invite_rate_limit();

-- 1.0.15: aparelhos para push remoto (APNs) e diagnóstico.
create table if not exists public.push_devices (
  token text primary key check (char_length(token) between 32 and 200),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  env text not null default 'production' check (env in ('development','production')),
  bundle text not null default '',
  updated_at timestamptz not null default now()
);
alter table public.push_devices enable row level security;
drop policy if exists "meus aparelhos" on public.push_devices;
create policy "meus aparelhos" on public.push_devices for all using (user_id = auth.uid()) with check (user_id = auth.uid());
-- 1.0.16: perfil estilo rede social: @tag única e recado curto.
alter table public.profiles add column if not exists handle text check (handle is null or handle ~ '^[a-z0-9._]{3,24}$');
alter table public.profiles add column if not exists note text check (note is null or char_length(note) <= 40);
create unique index if not exists profiles_handle_unique on public.profiles (handle) where handle is not null;

-- Somente o remetente cancela; somente o destinatário responde.
create or replace function public.validate_invite_transition() returns trigger language plpgsql as $$
begin
  if (to_jsonb(new) - 'status') <> (to_jsonb(old) - 'status') or old.status <> 'pending' or not (
    (auth.uid() = old.from_user and new.status = 'cancelled') or
    (auth.uid() = old.to_user and new.status in ('accepted','declined'))
  ) then raise exception 'Alteração de convite inválida'; end if;
  return new;
end $$;
drop trigger if exists validate_invite_transition on public.run_invites;
create trigger validate_invite_transition before update on public.run_invites
for each row execute function public.validate_invite_transition();

-- Pareamento de um Web Push com a conta anônima já autenticada no app.
create table if not exists public.push_pair_codes (
  code uuid primary key default gen_random_uuid(),
  user_id uuid not null unique default auth.uid() references auth.users on delete cascade,
  expires_at timestamptz not null default now() + interval '10 minutes'
);
alter table public.push_pair_codes enable row level security;
create or replace function public.create_push_pair_code() returns uuid
language plpgsql security definer set search_path = public as $$
declare result uuid;
begin
  if auth.uid() is null then raise exception 'Autenticação necessária'; end if;
  insert into push_pair_codes(user_id) values(auth.uid())
    on conflict(user_id) do update set code=gen_random_uuid(), expires_at=now()+interval '10 minutes'
    returning code into result;
  return result;
end $$;
revoke all on function public.create_push_pair_code() from public;
grant execute on function public.create_push_pair_code() to authenticated;

create table if not exists public.web_push_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null
);
alter table public.web_push_devices enable row level security;
create or replace function public.claim_web_push(code_input uuid, device jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare owner_id uuid;
begin
  delete from push_pair_codes where code=code_input and expires_at>now() returning user_id into owner_id;
  if owner_id is null then raise exception 'Código inválido ou expirado'; end if;
  insert into web_push_devices(user_id,endpoint,subscription) values(owner_id,device->>'endpoint',device)
    on conflict(endpoint) do update set user_id=excluded.user_id, subscription=excluded.subscription;
end $$;
revoke all on function public.claim_web_push(uuid,jsonb) from public, anon, authenticated;
grant execute on function public.claim_web_push(uuid,jsonb) to service_role;

create extension if not exists pg_net;
create or replace function public.send_social_event() returns trigger
language plpgsql security definer set search_path = '' as $$
declare secret text;
begin
  select decrypted_secret into secret from vault.decrypted_secrets where name='social_push_secret';
  if secret is not null then
    perform net.http_post(
      url:='https://owlcyhopdifljtlybucw.supabase.co/functions/v1/social-push',
      headers:=jsonb_build_object('Content-Type','application/json','x-event-secret',secret),
      body:=jsonb_build_object('table',tg_table_name,'type',tg_op,'record',to_jsonb(new),'old_record',to_jsonb(old))
    );
  end if;
  return new;
end $$;
revoke all on function public.send_social_event() from public;
drop trigger if exists social_event on public.run_invites;
create trigger social_event after insert or update of status on public.run_invites for each row execute function public.send_social_event();
drop trigger if exists social_event on public.follows;
create trigger social_event after insert on public.follows for each row execute function public.send_social_event();
drop trigger if exists social_event on public.stars;
create trigger social_event after insert on public.stars for each row execute function public.send_social_event();

-- Evita repetição concorrente sem modificar os convites já existentes.
create or replace function public.prevent_duplicate_invite() returns trigger language plpgsql set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.from_user::text || new.to_user::text, 0));
  if exists(select 1 from run_invites where from_user=new.from_user and to_user=new.to_user
      and kind=new.kind and date_trunc('minute',start_at)=date_trunc('minute',new.start_at)
      and status in ('pending','accepted')) then
    raise exception 'Já existe um convite para essa pessoa nesse horário.';
  end if;
  return new;
end $$;
drop trigger if exists prevent_duplicate_invite on public.run_invites;
create trigger prevent_duplicate_invite before insert on public.run_invites for each row execute function public.prevent_duplicate_invite();
-- 1.0.18: qualquer um dos dois cancela um convite confirmado; remetente cancela pendente; destinatário responde.
create or replace function public.validate_invite_transition() returns trigger language plpgsql as $$
begin
  if (to_jsonb(new) - 'status') <> (to_jsonb(old) - 'status') or not (
    (old.status = 'pending' and auth.uid() = old.from_user and new.status = 'cancelled') or
    (old.status = 'pending' and auth.uid() = old.to_user and new.status in ('accepted','declined')) or
    (old.status = 'accepted' and auth.uid() in (old.from_user, old.to_user) and new.status = 'cancelled')
  ) then raise exception 'Alteração de convite inválida'; end if;
  return new;
end $$;

-- 1.0.20: backup na nuvem por conta (cada pessoa só lê e grava a própria pasta).
insert into storage.buckets (id, name, public, file_size_limit) values ('backups', 'backups', false, 209715200)
on conflict (id) do update set public = false, file_size_limit = 209715200;
drop policy if exists "backup proprio ler" on storage.objects;
create policy "backup proprio ler" on storage.objects for select to authenticated using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "backup proprio gravar" on storage.objects;
create policy "backup proprio gravar" on storage.objects for insert to authenticated with check (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "backup proprio trocar" on storage.objects;
create policy "backup proprio trocar" on storage.objects for update to authenticated using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "backup proprio apagar" on storage.objects;
create policy "backup proprio apagar" on storage.objects for delete to authenticated using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
