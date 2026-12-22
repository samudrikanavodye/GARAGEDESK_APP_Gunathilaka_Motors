-- Run once as the "postgres" user (pgAdmin Query Tool, or SQL Shell / psql).
-- Replace CHANGE_ME with a strong password (letters and digits, at least 16 characters, no quotes)
-- and keep it: configure.ps1 asks for it.
-- The tables are created automatically when the server starts. There is no sample data:
-- the first person to open the app sets up the garage and the owner account.
CREATE USER garagedesk WITH PASSWORD 'CHANGE_ME';
CREATE DATABASE garagedesk OWNER garagedesk;
