CREATE USER garagedesk WITH PASSWORD 'garagedesk';

CREATE DATABASE garagedesk OWNER garagedesk;


use db garagedesk
psql -d garagedesk

SELECT * FROM garagedesk.customers
ORDER BY id ASC 

