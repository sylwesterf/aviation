-- Air Carrier Financial Reports (US DoT data)
-- Bureau of Transportation Statistics (TranStats) > Aviation Data Library > Air Carrier Financial Reports (Form 41 Financial Data)
-- https://www.transtats.bts.gov/Tables.asp?QO_VQ=EGI&QO_anzr=Nv4%FDPn44vr4%FDSv0n0pvny%FDer21465%FD%FLS14z%FDHE%FDSv0n0pvny%FDQn6n%FM&QO_fu146_anzr=Nv4%FDPn44vr4%FDSv0n0pvny

----------------------------------------------------
-- STEPS:
-- 0. download source data files: T_F41SCHEDULE_B43, L_AIRCRAFT_STATUS
-- 1. create airframe and aircraft engines inventory table
--  1.1. create staging table 
--  1.2. load/virtualize source csv data 
--  1.3. create target table and load data from staging
-- 2. create aircraft status lookup 
--  2.1. create staging table 
--  2.2. load/virtualize source csv data 
--  2.3. create target table and load data from staging
-- 3. define keys and indexes
-- 4. add comments 
-- 5. create presentation layer views
----------------------------------------------------

-- 1.1. staging table (heap DDL for psql COPY; uncomment and use 1.2.1 instead of 1.2.2 if pg_analytics is not supported)
DROP TABLE IF EXISTS air_oai_dims.f41_schedule_b43_fdw;
CREATE TABLE air_oai_dims.f41_schedule_b43_fdw
( 
	YEAR                                smallint        -- year_nbr
	, CARRIER                           varchar(3)      -- carrier_oai_code
	, CARRIER_NAME                      varchar(125)    -- carrier_name
	, MANUFACTURE_YEAR                  smallint        -- manufacture_year_nbr
	, UNIQUE_CARRIER_NAME               varchar(125)    -- carrier_unique_name
	, SERIAL_NUMBER                     varchar(25)     -- serial_nbr
	, TAIL_NUMBER                       varchar(25)     -- tail_nbr
	, AIRCRAFT_STATUS                   varchar(25)     -- aircraft_status_code
	, OPERATING_STATUS                  varchar(25)     -- operating_status_code
	, NUMBER_OF_SEATS                   integer         -- seats_qty
	, MANUFACTURER                      varchar(75)     -- manufacturer_name
	, AIRCRAFT_TYPE                     varchar(15)     -- aircraft_oai_type
	, MODEL                             varchar(25)     -- model_ref
	, CAPACITY_IN_POUNDS                integer         -- capacity_lbr
	, ACQUISITION_DATE                  date            -- acquisition_date
	, AIRLINE_ID                        smallint        -- airline_id
	, UNIQUE_CARRIER                    varchar(7)      -- carrier_unique_oai_code
);

-- 1.2. load aircraft types into air_oai_dims.aircraft_types_fdw
-- 1.2.1. psql-based data load
-- psql "postgres://..." -c "\copy air_oai_dims.f41_schedule_b43_fdw FROM 'T_F41SCHEDULE_B43.csv' CSV HEADER";
-- 1.2.2. pg_analytics load (S3 URI)
DROP TABLE IF EXISTS air_oai_dims.f41_schedule_b43_fdw;
DROP FOREIGN TABLE IF EXISTS air_oai_dims.f41_schedule_b43_fdw;
CREATE FOREIGN TABLE air_oai_dims.f41_schedule_b43_fdw ()
SERVER pg_analytics_s3
OPTIONS (files 's3://src-aviation/FIN/CSV/T_F41SCHEDULE_B43.csv');

-- 1.3. create and load air_oai_dims.airframe_and_engine_inventory_annual from f41_schedule_b43_fdw
drop table if exists air_oai_dims.airframe_and_engine_inventory_annual cascade;
create table air_oai_dims.airframe_and_engine_inventory_annual 
as
select 
    md5(f.YEAR::text ||'~'|| replace(f.CARRIER,' ','') ||'~'|| replace(upper(f.TAIL_NUMBER),' ','') ||'~'|| f.SERIAL_NUMBER)::char(32) as inventory_key 
     , ae.airline_entity_id
     , max(ae.airline_entity_key)::char(32) as airline_entity_key
     , max(replace(f.CARRIER,' ',''))::varchar(3) as airline_oai_code
     , f.YEAR as year_nbr
     , replace(upper(f.TAIL_NUMBER),' ','')::varchar(10) as tail_nbr
     , f.SERIAL_NUMBER::varchar(10) as serial_nbr
     , max(upper(f.MANUFACTURER))::varchar(75) as manufacturer_name
     , max(f.MODEL)::varchar(15) as model_ref
     , max(replace(f.AIRCRAFT_TYPE,' ',''))::varchar(10) as aircraft_oai_type
     , null::char(4) as aircraft_icao_type
     , null::varchar(3) as aircraft_iata_type
     , min(f.MANUFACTURE_YEAR)::smallint as manufacture_year_nbr
     , min(f.ACQUISITION_DATE)::date as acquisition_date
     , max(f.AIRCRAFT_STATUS)::char(1) as aircraft_status_code
     , max(f.OPERATING_STATUS)::char(1) as operating_status_ind
     , max(f.NUMBER_OF_SEATS) as seats_qty
     , max(f.CAPACITY_IN_POUNDS) as capacity_lbr
     , current_user::varchar(32) as created_by
     , current_timestamp::timestamp(0) as created_ts
     , null::varchar(25) as updated_by
     , null::timestamp(0) as updated_ts
from air_oai_dims.f41_schedule_b43_fdw f
left join (select * from air_oai_dims.airline_entities where operating_region_code = 'Domestic') ae 
  on replace(f.CARRIER,' ','') = replace(ae.airline_oai_code,' ','')
where (f.YEAR::text ||'-01-01')::date between source_from_date and coalesce(source_thru_date, current_date)
group by ae.airline_entity_id, f.YEAR, replace(upper(f.TAIL_NUMBER),' ',''), f.SERIAL_NUMBER, replace(f.CARRIER,' ','')
order by ae.airline_entity_id, f.YEAR, replace(upper(f.TAIL_NUMBER),' ',''), f.SERIAL_NUMBER;


-- 6.1. create staging table
DROP TABLE IF EXISTS air_oai_dims.aircraft_status_fdw;
CREATE TABLE air_oai_dims.aircraft_status_fdw
( 
	code char(1) not null
	, description varchar(255) not null
);

-- 2.2. load aircraft types into air_oai_dims.aircraft_status_fdw
-- 2.2.1. psql-based data load
-- psql "postgres://..." -c "\copy air_oai_dims.aircraft_status_fdw FROM 'L_AIRCRAFT_STATUS.csv' CSV HEADER;"
-- 2.2.2. pg_analytics load (S3 URI)
DROP TABLE IF EXISTS air_oai_dims.aircraft_status_fdw;
DROP FOREIGN TABLE IF EXISTS air_oai_dims.aircraft_status_fdw;
CREATE FOREIGN TABLE air_oai_dims.aircraft_status_fdw ()
SERVER pg_analytics_s3
OPTIONS (files 's3://src-aviation/FIN/CSV/L_AIRCRAFT_STATUS.csv');

-- 6.3. define final dimensional table and load the data
drop table if exists air_oai_dims.aircraft_status;
create table air_oai_dims.aircraft_status
(
  aircraft_status_code char(1) not null,
  aircraft_status_desc varchar(55) not null,
  created_by varchar(32) not null,
  created_ts timestamp not null
);

insert into air_oai_dims.aircraft_status
(
  aircraft_status_code
  , aircraft_status_desc
  , created_by
  , created_ts
)
select code as aircraft_status_code
        ,description as aircraft_status_desc
        ,current_user as created_by
        ,current_timestamp as created_ts
from air_oai_dims.aircraft_status_fdw;


-- 3. define keys and indexes
alter table air_oai_dims.airframe_and_engine_inventory_annual add constraint airframe_and_engine_inventory_annual_pk primary key (inventory_key);
create unique index airframe_and_engine_inventory_annual_nk on air_oai_dims.airframe_and_engine_inventory_annual (airline_entity_id, year_nbr, tail_nbr, serial_nbr);

-- 4. add comments 
comment on table air_oai_dims.airframe_and_engine_inventory_annual is 'Annual Inventory of Airframe and Aircraft Engines.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.inventory_key is 'composite hashed key of year_nbr~airline_oai_code~tail_nbr~serial_nbr.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.airline_entity_id is 'Foreign key column to air_oai_dims.airline_entities.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.airline_entity_key is 'Alternate Foreign key column to air_oai_dims.airline_entities.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.airline_oai_code is 'Code assigned by IATA and commonly used to identify a carrier. As the same code may have been assigned to different carriers over time, the code is not always unique. For analysis, use the Unique Carrier Code.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.year_nbr is 'Year that this inventory record applies, or was conducted.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.tail_nbr is 'Tail Number, this should be the registered number with the FAA, and painted on the aircraft.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.serial_nbr is 'Serial Number, this should be the sequential number aspplied by the manufacturer to this airframe.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.manufacturer_name  is 'Company that initially produced this airframe.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.model_ref is 'Model reference, a short code that identifies the model (or class) for this airframe.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.aircraft_oai_type is 'This should be a FK reference to air_oai_dims.aircraft_types, but seems incomplete.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.aircraft_icao_type is 'The standard code published by ICAO for this aircraft model.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.aircraft_iata_type is 'The standard code published by IATA for this aircraft model.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.manufacture_year_nbr is 'the year that this airframe was produced.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.acquisition_date is 'Date that this airframe was acquired or placed in service by this airline.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.aircraft_status_code is 'Aircraft Status - unknown codes.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.operating_status_ind is 'Operating Status, Y for operation, N for non-operational.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.seats_qty is 'Number Of Seats available for passengers.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.capacity_lbr is 'Available Capacity in Pounds, presumably payload.';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.created_by is 'audit column, who loaded this row?';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.created_ts is 'audit column, when was this row loaded?';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.updated_by is 'audit column, who modified this row?';
comment on column air_oai_dims.airframe_and_engine_inventory_annual.updated_ts is 'audit column, when was this row modified?';

-- 5. create presentation layer views
-- drop view if exists airlines_pg.airframe_and_engine_inventory_annual_v;
/*
create or replace view airlines_pg.airframe_and_engine_inventory_annual_v as
select 
	inventory_key
	, year_nbr 
	, airline_oai_code -- CARRIER
	, tail_nbr
	, serial_nbr 
	, airline_entity_id	
	, airline_entity_key
	, manufacturer_name
	, model_ref
	, aircraft_oai_type
	, aircraft_icao_type
	, aircraft_iata_type
	, manufacture_year_nbr
	, acquisition_date
	, aircraft_status_code
	, operating_status_ind
	, seats_qty
	, capacity_lbr
from air_oai_dims.airframe_and_engine_inventory_annual;
*/

-- drop view if exists airlines_pg.airline_aircraft_by_tail_v;
CREATE OR REPLACE VIEW airlines_pg.airline_aircraft_by_tail_v AS 
SELECT 
	airline_entity_id,
	tail_nbr,
    max(airline_entity_key) AS airline_entity_key,
    max(airline_oai_code::text) AS airline_oai_code, -- CARRIER
    min(year_nbr) AS min_year_nbr,
    max(year_nbr) AS max_year_nbr,
    max(serial_nbr::text) AS serial_nbr,
    max(manufacturer_name::text) AS manufacturer_name,
    max(manufacture_year_nbr) AS manufacture_year_nbr,
    max(seats_qty) AS seats_qty,
    max(capacity_lbr) AS capacity_lbr
FROM air_oai_dims.airframe_and_engine_inventory_annual
GROUP BY airline_entity_id, tail_nbr;

-- drop view if exists airlines_pg.aircraft_status_v;
CREATE OR REPLACE VIEW airlines_pg.aircraft_status_v AS 
select aircraft_status_code
        ,aircraft_status_desc
from air_oai_dims.aircraft_status;
