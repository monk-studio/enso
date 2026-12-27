-- The apps the server looks after; it takes nothing from any other. Everything it stores says which app it belongs to
CREATE TABLE apps (
  -- The bundle identifier, which is also what an app calls itself in what it sends
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  added INTEGER NOT NULL
) STRICT;
