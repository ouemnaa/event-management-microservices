import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import java.nio.file.*;
import java.sql.*;
import java.time.Instant;

/** Read-only real MySQL/Hikari reconnect probe. Never issues DDL or business writes. */
public class DatabaseRecoveryProbe {
    static String identity(HikariDataSource pool) throws SQLException {
        try (var connection = pool.getConnection()) {
            connection.setReadOnly(true);
            try (var statement = connection.createStatement();
                 var result = statement.executeQuery("SELECT DATABASE(), @@server_uuid")) {
                result.next();
                return result.getString(1) + ":" + result.getString(2);
            }
        }
    }
    static void await(Path marker) throws Exception {
        long deadline = System.nanoTime() + 30_000_000_000L;
        while (!Files.exists(marker)) {
            if (System.nanoTime() > deadline) throw new IllegalStateException("Probe phase deadline exceeded");
            Thread.sleep(100);
        }
    }
    public static void main(String[] args) throws Exception {
        var directory = Path.of(args[0]);
        var config = new HikariConfig();
        config.setJdbcUrl(System.getenv("RECOVERY_PROBE_DB_URL"));
        config.setUsername(System.getenv("RECOVERY_PROBE_DB_USERNAME"));
        config.setPassword(System.getenv("RECOVERY_PROBE_DB_PASSWORD"));
        config.setMaximumPoolSize(2);
        config.setMinimumIdle(0);
        config.setConnectionTimeout(2000);
        config.setValidationTimeout(1000);
        config.setReadOnly(true);
        try (var pool = new HikariDataSource(config)) {
            var before = identity(pool);
            Files.writeString(directory.resolve("baseline-ready"), Instant.now().toString());
            await(directory.resolve("outage"));
            boolean failed = false;
            long deadline = System.nanoTime() + 15_000_000_000L;
            while (System.nanoTime() < deadline) {
                try { identity(pool); } catch (SQLException expected) { failed = true; break; }
                Thread.sleep(200);
            }
            if (!failed) throw new IllegalStateException("Controlled outage did not reject the read");
            Files.writeString(directory.resolve("outage-detected"), Instant.now().toString());
            await(directory.resolve("restore"));
            String after = null;
            long started = System.nanoTime();
            deadline = started + 20_000_000_000L;
            while (System.nanoTime() < deadline) {
                try { after = identity(pool); break; } catch (SQLException expected) { Thread.sleep(200); }
            }
            if (!before.equals(after)) throw new IllegalStateException("Database identity changed or reconnect failed");
            Files.writeString(directory.resolve("result.json"),
                "{\"success\":true,\"samePool\":true,\"sameDatabase\":true,\"readOnly\":true,\"reconnectMilliseconds\":"
                + (System.nanoTime()-started)/1_000_000 + "}");
        }
    }
}
