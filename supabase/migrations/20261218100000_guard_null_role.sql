-- current_user_role() is null for callers without a profile (including anon).
-- `null <> 'admin'` is null, not true, so the admin checks below were skipped
-- for those callers. Treat a missing role as "not admin".
--
-- Supabase also grants EXECUTE on new public functions to anon directly, so the
-- earlier `revoke all ... from public` did not stop anonymous calls.

create or replace function public.publish_team_guidance(p_team_id uuid)
returns public.team_guidance
language plpgsql security definer set search_path = public
as $$
declare
  guidance public.team_guidance;
begin
  if coalesce(public.current_user_role(), '') <> 'admin' then
    raise exception 'Only admins can publish team guidance';
  end if;
  select * into guidance from public.team_guidance
    where team_id = p_team_id for update;
  if not found or length(trim(guidance.draft_text)) = 0 then
    raise exception 'Save a nonempty draft before publishing';
  end if;
  update public.team_guidance
    set published_text = guidance.draft_text,
        published_version = guidance.published_version + 1,
        published_at = now(), updated_at = now(), updated_by = auth.uid()
    where team_id = p_team_id returning * into guidance;
  insert into public.team_guidance_versions(team_id, version, content, published_by)
    values (p_team_id, guidance.published_version, guidance.published_text, auth.uid());
  return guidance;
end $$;
revoke all on function public.publish_team_guidance(uuid) from public, anon;
grant execute on function public.publish_team_guidance(uuid) to authenticated;

create or replace function public.guard_profile_privileges()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if auth.role() = 'authenticated'
     and (new.role is distinct from old.role or new.team_id is distinct from old.team_id)
     and coalesce(public.current_user_role(), '') <> 'admin' then
    raise exception 'Only admins can change profile roles or teams';
  end if;
  return new;
end $$;
