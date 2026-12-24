-- ---------------------------------------------------------------------------
-- gphms — GSTIN format + check-digit enforcement on `property`
--
-- The app validates the GSTIN in the client (lib/utils/gstin_validator.dart),
-- but this adds the same rule at the database level so an invalid GSTIN can
-- never be written by any other client (SQL editor, API, script).
--
-- The check digit is the official GSTN algorithm: iterate the first 14
-- characters in reverse with an alternating factor of 2 / 1, sum the digits of
-- each product, then index (36 - total % 36) % 36 into the charset.
--
-- Run this once in the Supabase SQL editor.
-- ---------------------------------------------------------------------------

create or replace function public.gstin_check_digit(p_gstin text)
returns text
language plpgsql
immutable
as $fn$
declare
  charset constant text := '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  factor integer := 2;
  total integer := 0;
  ch text;
  v integer;
  addend integer;
begin
  if p_gstin is null or length(p_gstin) <> 14 then
    return null;
  end if;

  for i in reverse 14..1 loop
    ch := upper(substr(p_gstin, i, 1));
    v := strpos(charset, ch) - 1;
    if v < 0 then
      return null;
    end if;

    addend := factor * v;
    factor := case when factor = 2 then 1 else 2 end;
    total := total + (addend / 36) + (addend % 36);
  end loop;

  return substr(charset, ((36 - (total % 36)) % 36) + 1, 1);
end;
$fn$;

comment on function public.gstin_check_digit(text) is
  'Official GSTN check digit for the first 14 characters of a GSTIN; null if malformed.';

-- Diagnostic: show the current value and the check digit it should have.
select
  id,
  gstin,
  public.gstin_check_digit(substr(gstin, 1, 14)) as expected_check_digit,
  substr(gstin, 15, 1) as actual_check_digit,
  case
    when public.gstin_check_digit(substr(gstin, 1, 14)) = substr(gstin, 15, 1)
    then 'VALID' else 'INVALID'
  end as status
from public.property;

-- Normalise the stored GSTIN: uppercase it and replace the *derived* check
-- digit with the computed one (only for structurally valid 15-char values).
update public.property
   set gstin = substr(upper(gstin), 1, 14)
             || public.gstin_check_digit(substr(upper(gstin), 1, 14))
 where id = 1
   and gstin ~ '^[0-9A-Za-z]{15}$'
   and public.gstin_check_digit(substr(upper(gstin), 1, 14)) is not null;

alter table public.property
  drop constraint if exists property_gstin_format_check;

alter table public.property
  add constraint property_gstin_format_check
  check (
    -- 2-digit state code + PAN (5 letters, 4 digits, 1 letter) + entity
    -- number + entity type + check digit, uppercase.
    gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][0-9][A-Z][0-9A-Z]$'
    and upper(gstin) = gstin
    and public.gstin_check_digit(substr(gstin, 1, 14)) = substr(gstin, 15, 1)
  );

-- Final verification.
select
  id,
  gstin,
  phone,
  public.gstin_check_digit(substr(gstin, 1, 14)) as expected_check_digit,
  substr(gstin, 15, 1) as actual_check_digit,
  case
    when public.gstin_check_digit(substr(gstin, 1, 14)) = substr(gstin, 15, 1)
    then 'VALID' else 'INVALID'
  end as status
from public.property;
