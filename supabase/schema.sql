-- 훈냐리의 냉장고 Supabase 스키마
-- Supabase 대시보드 > SQL Editor에 전체를 붙여넣고 Run 하세요.
-- 여러 번 실행해도 안전하게 작성했습니다.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.fridges (
    id uuid primary key default gen_random_uuid(),
    owner_id uuid not null references auth.users(id) on delete cascade,
    created_at timestamptz not null default now()
);

create table if not exists public.fridge_members (
    fridge_id uuid not null references public.fridges(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    joined_at timestamptz not null default now(),
    primary key (fridge_id, user_id)
);

create table if not exists public.fridge_invites (
    id uuid primary key default gen_random_uuid(),
    fridge_id uuid not null references public.fridges(id) on delete cascade,
    code_hash text not null unique,
    created_by uuid not null references auth.users(id) on delete cascade,
    expires_at timestamptz not null,
    used_at timestamptz,
    created_at timestamptz not null default now()
);

create table if not exists public.invite_attempts (
    id bigint generated always as identity primary key,
    user_id uuid not null,
    attempted_at timestamptz not null default now()
);

create table if not exists public.ingredients (
    id uuid primary key,
    fridge_id uuid not null references public.fridges(id) on delete cascade,
    name text not null check (char_length(btrim(name)) between 1 and 100),
    expiration_date date not null,
    compartment text not null check (compartment in ('fridge', 'freezer1', 'freezer2')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    version bigint not null default 1,
    updated_by uuid references auth.users(id) on delete set null
);

create index if not exists ingredients_fridge_idx
    on public.ingredients (fridge_id, created_at);
create index if not exists invite_attempts_user_time_idx
    on public.invite_attempts (user_id, attempted_at desc);

alter table public.fridges enable row level security;
alter table public.fridge_members enable row level security;
alter table public.fridge_invites enable row level security;
alter table public.invite_attempts enable row level security;
alter table public.ingredients enable row level security;

revoke all on public.fridges from anon, authenticated;
revoke all on public.fridge_members from anon, authenticated;
revoke all on public.fridge_invites from anon, authenticated;
revoke all on public.invite_attempts from anon, authenticated;
revoke all on public.ingredients from anon, authenticated;

grant select on public.fridge_members to authenticated;
grant select, insert, update on public.ingredients to authenticated;

drop policy if exists fridge_members_select_own on public.fridge_members;
create policy fridge_members_select_own
    on public.fridge_members
    for select
    to authenticated
    using ((select auth.uid()) = user_id);

drop policy if exists ingredients_select_member on public.ingredients;
create policy ingredients_select_member
    on public.ingredients
    for select
    to authenticated
    using (
        exists (
            select 1
            from public.fridge_members m
            where m.fridge_id = ingredients.fridge_id
              and m.user_id = (select auth.uid())
        )
    );

drop policy if exists ingredients_insert_member on public.ingredients;
create policy ingredients_insert_member
    on public.ingredients
    for insert
    to authenticated
    with check (
        updated_by = (select auth.uid())
        and exists (
            select 1
            from public.fridge_members m
            where m.fridge_id = ingredients.fridge_id
              and m.user_id = (select auth.uid())
        )
    );

drop policy if exists ingredients_update_member on public.ingredients;
create policy ingredients_update_member
    on public.ingredients
    for update
    to authenticated
    using (
        exists (
            select 1
            from public.fridge_members m
            where m.fridge_id = ingredients.fridge_id
              and m.user_id = (select auth.uid())
        )
    )
    with check (
        updated_by = (select auth.uid())
        and exists (
            select 1
            from public.fridge_members m
            where m.fridge_id = ingredients.fridge_id
              and m.user_id = (select auth.uid())
        )
    );

create or replace function public.prepare_ingredient_insert()
returns trigger
language plpgsql
as $$
begin
    new.version := 1;
    new.created_at := now();
    new.updated_at := now();
    new.deleted_at := null;
    return new;
end;
$$;

drop trigger if exists ingredients_prepare_insert on public.ingredients;
create trigger ingredients_prepare_insert
    before insert on public.ingredients
    for each row
    execute function public.prepare_ingredient_insert();

create or replace function public.touch_ingredient()
returns trigger
language plpgsql
as $$
begin
    new.id := old.id;
    new.fridge_id := old.fridge_id;
    new.created_at := old.created_at;
    new.version := old.version + 1;
    new.updated_at := now();
    return new;
end;
$$;

drop trigger if exists ingredients_touch on public.ingredients;
create trigger ingredients_touch
    before update on public.ingredients
    for each row
    execute function public.touch_ingredient();

create or replace function public.create_fridge()
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_fridge_id uuid;
begin
    if v_uid is null then
        raise exception 'not_authenticated';
    end if;

    insert into public.fridges (owner_id)
    values (v_uid)
    returning id into v_fridge_id;

    insert into public.fridge_members (fridge_id, user_id)
    values (v_fridge_id, v_uid);

    return v_fridge_id;
end;
$$;

create or replace function public.create_invite(p_fridge_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    v_code text;
    v_hash text;
    v_bytes bytea;
    i integer;
begin
    if v_uid is null then
        raise exception 'not_authenticated';
    end if;

    if not exists (
        select 1
        from public.fridge_members
        where fridge_id = p_fridge_id
          and user_id = v_uid
    ) then
        raise exception 'not_a_member';
    end if;

    delete from public.fridge_invites
    where fridge_id = p_fridge_id
      and used_at is null;

    loop
        v_code := '';
        v_bytes := extensions.gen_random_bytes(8);
        for i in 0..7 loop
            v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, i) % 32) + 1, 1);
        end loop;
        v_hash := encode(sha256(convert_to(v_code, 'UTF8')), 'hex');

        begin
            insert into public.fridge_invites (fridge_id, code_hash, created_by, expires_at)
            values (p_fridge_id, v_hash, v_uid, now() + interval '24 hours');
            return v_code;
        exception when unique_violation then
            -- 코드 충돌이면 다시 생성
        end;
    end loop;
end;
$$;

create or replace function public.join_fridge(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_code text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
    v_hash text;
    v_invite public.fridge_invites%rowtype;
    v_attempts integer;
    v_members integer;
begin
    if v_uid is null then
        return jsonb_build_object('ok', false, 'error', 'not_authenticated');
    end if;

    select count(*)
    into v_attempts
    from public.invite_attempts
    where user_id = v_uid
      and attempted_at > now() - interval '10 minutes';

    if v_attempts >= 10 then
        return jsonb_build_object('ok', false, 'error', 'too_many_attempts');
    end if;

    v_hash := encode(sha256(convert_to(v_code, 'UTF8')), 'hex');

    select *
    into v_invite
    from public.fridge_invites
    where code_hash = v_hash
      and used_at is null
      and expires_at > now()
    for update;

    if not found then
        insert into public.invite_attempts (user_id) values (v_uid);
        return jsonb_build_object('ok', false, 'error', 'invalid_code');
    end if;

    -- 이미 멤버면 코드를 소모하지 않는다.
    if exists (
        select 1 from public.fridge_members
        where fridge_id = v_invite.fridge_id and user_id = v_uid
    ) then
        return jsonb_build_object('ok', true, 'fridge_id', v_invite.fridge_id);
    end if;

    select count(*) into v_members
    from public.fridge_members
    where fridge_id = v_invite.fridge_id;

    if v_members >= 2 then
        return jsonb_build_object('ok', false, 'error', 'fridge_full');
    end if;

    insert into public.fridge_members (fridge_id, user_id)
    values (v_invite.fridge_id, v_uid);

    update public.fridge_invites
    set used_at = now()
    where id = v_invite.id;

    return jsonb_build_object('ok', true, 'fridge_id', v_invite.fridge_id);
end;
$$;

create or replace function public.leave_fridge(p_fridge_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_owner uuid;
    v_next_owner uuid;
begin
    if v_uid is null then
        raise exception 'not_authenticated';
    end if;

    select owner_id into v_owner
    from public.fridges
    where id = p_fridge_id;

    if not found then
        return true;
    end if;

    delete from public.fridge_members
    where fridge_id = p_fridge_id
      and user_id = v_uid;

    if v_owner = v_uid then
        select user_id into v_next_owner
        from public.fridge_members
        where fridge_id = p_fridge_id
        order by joined_at asc
        limit 1;

        if v_next_owner is null then
            delete from public.fridges where id = p_fridge_id;
        else
            update public.fridges
            set owner_id = v_next_owner
            where id = p_fridge_id;
        end if;
    end if;

    return true;
end;
$$;

create or replace function public.reset_sharing(p_fridge_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
begin
    if v_uid is null then
        raise exception 'not_authenticated';
    end if;

    if not exists (
        select 1
        from public.fridges
        where id = p_fridge_id
          and owner_id = v_uid
    ) then
        raise exception 'not_owner';
    end if;

    delete from public.fridge_members
    where fridge_id = p_fridge_id
      and user_id <> v_uid;

    delete from public.fridge_invites
    where fridge_id = p_fridge_id;

    return public.create_invite(p_fridge_id);
end;
$$;

revoke execute on function public.create_fridge() from public, anon;
revoke execute on function public.create_invite(uuid) from public, anon;
revoke execute on function public.join_fridge(text) from public, anon;
revoke execute on function public.reset_sharing(uuid) from public, anon;
revoke execute on function public.leave_fridge(uuid) from public, anon;

grant execute on function public.create_fridge() to authenticated;
grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.join_fridge(text) to authenticated;
grant execute on function public.reset_sharing(uuid) to authenticated;
grant execute on function public.leave_fridge(uuid) to authenticated;
