CREATE TABLE bookings (
  id          integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  traveler    text NOT NULL,
  destination text NOT NULL,
  price       numeric(10,2) NOT NULL CHECK (price > 0),
  commission  numeric(10,2) NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

INSERT INTO bookings (traveler, destination, price, commission, created_at)
SELECT 'Traveler ' || n,
       (ARRAY['Rome', 'Accra', 'Cancun', 'Tokyo', 'Paris'])[1 + n % 5],
       500 + n * 3,
       round((500 + n * 3) * 0.12, 2),
       timestamptz '2026-01-01 12:00+00' + n * interval '6 hours'
FROM generate_series(1, 500) AS n;
