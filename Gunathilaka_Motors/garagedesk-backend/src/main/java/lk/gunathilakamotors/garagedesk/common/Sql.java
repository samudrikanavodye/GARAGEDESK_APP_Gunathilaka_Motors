package lk.gunathilakamotors.garagedesk.common;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.StringJoiner;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Component;

/**
 * Thin helper over NamedParameterJdbcTemplate. Parameters are given as
 * name/value pairs: sql.list("SELECT ... WHERE id = :id", "id", id).
 * Rows come back as maps whose keys are the SQL column aliases, so the JSON
 * field names are written directly in the queries ("customerId" etc.).
 */
@Component
public class Sql {

    private final NamedParameterJdbcTemplate jdbc;

    public Sql(NamedParameterJdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public static MapSqlParameterSource params(Object... kv) {
        if (kv.length % 2 != 0) throw new IllegalArgumentException("params need name/value pairs");
        MapSqlParameterSource p = new MapSqlParameterSource();
        for (int i = 0; i < kv.length; i += 2) p.addValue((String) kv[i], kv[i + 1]);
        return p;
    }

    public List<Map<String, Object>> list(String sql, Object... kv) {
        return jdbc.queryForList(sql, params(kv));
    }

    public List<Map<String, Object>> list(String sql, MapSqlParameterSource p) {
        return jdbc.queryForList(sql, p);
    }

    /** First row or null. */
    public Map<String, Object> one(String sql, Object... kv) {
        List<Map<String, Object>> rows = list(sql, kv);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public <T> T value(String sql, Class<T> type, Object... kv) {
        List<T> rows = jdbc.queryForList(sql, params(kv), type);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public int update(String sql, Object... kv) {
        return jdbc.update(sql, params(kv));
    }

    /** Runs an INSERT ... RETURNING id. */
    public UUID insert(String sql, Object... kv) {
        return jdbc.queryForObject(sql, params(kv), UUID.class);
    }

    /** UPDATE table SET col = :col, ... WHERE id = :id for the given columns. */
    public int patch(String table, UUID id, Map<String, Object> columns, boolean touch) {
        if (columns.isEmpty() && !touch) return 0;
        StringJoiner set = new StringJoiner(", ");
        MapSqlParameterSource p = new MapSqlParameterSource("id", id);
        for (Map.Entry<String, Object> e : columns.entrySet()) {
            set.add(e.getKey() + " = :" + e.getKey());
            p.addValue(e.getKey(), e.getValue());
        }
        if (touch) set.add("updated_at = now()");
        return jdbc.update("UPDATE " + table + " SET " + set + " WHERE id = :id", p);
    }

    public static Map<String, Object> cols() {
        return new LinkedHashMap<>();
    }
}
