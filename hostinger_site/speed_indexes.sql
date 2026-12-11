-- Spareprice: one-time speed-up for an existing price_history table.
--
-- Two indexes that let the dashboard find the newest price of every part,
-- and the newest checks, without reading the whole table each time. The
-- table grows with every scrape, so without them the dashboard gets slower
-- each week.
--
-- How to run it: hPanel > Databases > phpMyAdmin > choose the database on
-- the left > SQL tab > paste everything below > Go.
--
-- It only adds indexes: no row is changed or deleted. It can take a minute
-- on a big table; the site keeps working meanwhile. If phpMyAdmin answers
-- "Duplicate key name", the indexes are already there and nothing is needed.

ALTER TABLE price_history
  ADD INDEX idx_latest (status, brand, model, part, date),
  ADD INDEX idx_recent (date, id);
