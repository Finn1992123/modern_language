begin;

drop function public.get_headteacher_student_progress(uuid);

create function public.get_headteacher_student_progress(input_class_id uuid default null)
returns table (
  student_id uuid,
  student_name text,
  language text,
  class_names text,
  overall numeric,
  reading numeric,
  vocabulary numeric,
  grammar numeric,
  writing numeric,
  listening numeric,
  speaking numeric,
  homework numeric,
  effort numeric
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.current_user_is_headteacher() then
    raise exception 'Headteacher access required' using errcode = '42501';
  end if;

  -- The filter selects students. Their language averages include all their
  -- classes, just as get_student_language_summaries does.
  return query
  select s.id, s.name::text, lower(btrim(c.language)),
    string_agg(distinct c.name::text, ', ' order by c.name::text),
    round(avg(mark.value)::numeric, 2),
    round(avg(sg.reading)::numeric, 2),
    round(avg(sg.vocabulary)::numeric, 2),
    round(avg(sg.grammar)::numeric, 2),
    round(avg(sg.writing)::numeric, 2),
    round(avg(sg.listening)::numeric, 2),
    round(avg(sg.speaking)::numeric, 2),
    round(avg(sg.homework)::numeric, 2),
    round(avg(sg.effort)::numeric, 2)
  from public.students s
  join public.students_language sl on sl.student_id = s.id
  join public.classes c on c.id = sl.class_id
  left join public.students_grades sg
    on sg.student_language_id = sl.id and sg.student_id = s.id
  cross join lateral (values (sg.reading), (sg.vocabulary), (sg.grammar),
    (sg.writing), (sg.listening), (sg.speaking), (sg.homework), (sg.effort)) mark(value)
  where nullif(btrim(c.language), '') is not null
    and (input_class_id is null or exists (
      select 1 from public.students_language selected
      where selected.student_id = s.id and selected.class_id = input_class_id
    ))
  group by s.id, s.name, lower(btrim(c.language))
  order by s.name, s.id, lower(btrim(c.language));
end;
$$;

revoke all on function public.get_headteacher_student_progress(uuid) from public, anon;
grant execute on function public.get_headteacher_student_progress(uuid) to authenticated;

commit;
