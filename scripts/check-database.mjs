import pg from "pg";

const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  throw new Error("DATABASE_URL must be set in the server environment");
}

const client = new pg.Client({
  connectionString,
  connectionTimeoutMillis: 5000,
});

try {
  await client.connect();
  const result = await client.query(
    "SELECT current_database() AS database_name, current_setting('server_version') AS server_version",
  );
  console.log(
    `Connected to ${result.rows[0].database_name} (PostgreSQL ${result.rows[0].server_version})`,
  );
} finally {
  await client.end();
}
