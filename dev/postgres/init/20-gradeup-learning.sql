SELECT 'CREATE DATABASE gradeup_learning OWNER postgres CONNECTION LIMIT 50'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'gradeup_learning')\gexec

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'gradeup_learning') THEN
    CREATE ROLE gradeup_learning LOGIN CONNECTION LIMIT 50 PASSWORD '12345678';
  ELSE
    ALTER ROLE gradeup_learning LOGIN CONNECTION LIMIT 50 PASSWORD '12345678';
  END IF;
END
$$;

\connect gradeup_learning

GRANT CREATE ON DATABASE gradeup_learning TO gradeup_learning;
GRANT CREATE, USAGE ON SCHEMA public TO gradeup_learning;
