-- gphms — seed data for a 32-room property
-- Run AFTER schema.sql. SAC codes / GST rates are configurable per row;
-- verify against your CA before going live.

-- ---------------------------------------------------------------------------
-- Room categories (SAC 996331 = hotel accommodation; 12% up to ₹7,500/night,
-- 18% above — set gst_rate per category accordingly)
-- ---------------------------------------------------------------------------
insert into room_category (name, base_price, sac_code, gst_rate) values
  ('Standard',       1500, '996331', 12),
  ('Deluxe',         2500, '996331', 12),
  ('Suite',          4500, '996331', 12),
  ('Premium Suite',  8000, '996331', 18)   -- > ₹7,500/night => 18%
on conflict (name) do nothing;

-- ---------------------------------------------------------------------------
-- Billable extras (edit prices / SAC / GST as needed)
-- ---------------------------------------------------------------------------
insert into extra_item (name, price, sac_code, gst_rate) values
  ('Restaurant / food',  500, '996331', 5),
  ('Minibar',            200, '996331', 5),
  ('Laundry',            300, '999794', 18),
  ('Parking',            100, '99773',  18),
  ('Airport pickup',     800, '9969',   5)
on conflict (name) do nothing;

-- ---------------------------------------------------------------------------
-- 32 rooms, 3 floors:
--   Floor 1: 101–112 (12)   Floor 2: 201–212 (12)   Floor 3: 301–308 (8)
-- ---------------------------------------------------------------------------
insert into room (number, category_id, floor, status)
select r.number,
       (select id from room_category where name = r.cat),
       r.floor,
       'available'
from (values
  ('101','Standard',1), ('102','Standard',1), ('103','Standard',1), ('104','Standard',1),
  ('105','Deluxe',1),   ('106','Deluxe',1),   ('107','Deluxe',1),   ('108','Deluxe',1),
  ('109','Suite',1),    ('110','Suite',1),    ('111','Suite',1),    ('112','Suite',1),
  ('201','Standard',2), ('202','Standard',2), ('203','Standard',2), ('204','Standard',2),
  ('205','Standard',2), ('206','Standard',2),
  ('207','Deluxe',2),   ('208','Deluxe',2),   ('209','Deluxe',2),   ('210','Deluxe',2),
  ('211','Premium Suite',2), ('212','Premium Suite',2),
  ('301','Deluxe',3),   ('302','Deluxe',3),   ('303','Deluxe',3),   ('304','Deluxe',3),
  ('305','Suite',3),    ('306','Suite',3),    ('307','Suite',3),    ('308','Suite',3)
) as r(number, cat, floor)
on conflict (number) do nothing;
