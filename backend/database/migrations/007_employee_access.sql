BEGIN;

ALTER TABLE users ADD COLUMN employee_access TEXT[] NOT NULL
  DEFAULT ARRAY['view_inventory', 'register_movements', 'confirm_sales']
  CHECK (employee_access <@ ARRAY['view_inventory', 'register_movements', 'confirm_sales']);

COMMIT;
