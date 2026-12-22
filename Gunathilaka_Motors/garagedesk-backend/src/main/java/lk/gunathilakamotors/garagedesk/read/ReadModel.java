package lk.gunathilakamotors.garagedesk.read;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.common.Sql;

/**
 * All reads that build the JSON shapes the app uses. Column aliases are the
 * JSON field names. Dates come back as 'YYYY-MM-DD' text, times as 'HH:MM'.
 */
@Component
public class ReadModel {

    public static final String SETTINGS = """
            SELECT name, tagline, address, phone, email, reg, tax_rate AS "taxRate", labour_rate AS "labourRate"
              FROM garage_settings WHERE id = 1""";
    public static final String TECH_COLS = "id, name, role, phone, clocked_in AS \"clockedIn\", active";
    public static final String CUSTOMER_COLS = "id, name, phone, email, address, created_at AS \"createdAt\"";
    public static final String VEHICLE_COLS = "id, customer_id AS \"customerId\", reg, make, model, year, fuel, odo";
    public static final String PART_COLS = "id, sku, name, cat, unit, price, cost, stock, reorder";

    private static final String JOB_SELECT = """
            SELECT j.id, j.no, j.customer_id AS "customerId", j.vehicle_id AS "vehicleId", j.technician_id AS "techId",
                   j.type, j.status, j.date::text AS date, to_char(j.start_time, 'HH24:MI') AS start, j.hours,
                   j.odo_in AS "odoIn", j.complaint, j.signature, j.signed_at AS "signedAt",
                   j.created_at AS "createdAt", j.updated_at AS "updatedAt",
                   (SELECT i.id FROM invoices i WHERE i.job_id = j.id AND i.status <> 'Void' LIMIT 1) AS "invoiceId"
              FROM jobs j
             WHERE %s
             ORDER BY j.date, j.start_time, j.no""";

    private final Sql sql;

    public ReadModel(Sql sql) {
        this.sql = sql;
    }

    public Map<String, Object> settings() {
        return sql.one(SETTINGS);
    }

    public List<Map<String, Object>> technicians() {
        return sql.list("SELECT " + TECH_COLS + " FROM technicians WHERE active ORDER BY created_at, name");
    }

    public Map<String, Object> technician(UUID id) {
        return sql.one("SELECT " + TECH_COLS + " FROM technicians WHERE id = :id", "id", id);
    }

    public List<Map<String, Object>> customers() {
        return sql.list("SELECT " + CUSTOMER_COLS + " FROM customers ORDER BY name");
    }

    public Map<String, Object> customer(UUID id) {
        return sql.one("SELECT " + CUSTOMER_COLS + " FROM customers WHERE id = :id", "id", id);
    }

    public List<Map<String, Object>> vehicles() {
        return sql.list("SELECT " + VEHICLE_COLS + " FROM vehicles ORDER BY reg");
    }

    public List<Map<String, Object>> vehiclesOf(UUID customerId) {
        return sql.list("SELECT " + VEHICLE_COLS + " FROM vehicles WHERE customer_id = :c ORDER BY reg", "c", customerId);
    }

    public Map<String, Object> vehicle(UUID id) {
        return sql.one("SELECT " + VEHICLE_COLS + " FROM vehicles WHERE id = :id", "id", id);
    }

    public List<Map<String, Object>> parts() {
        return sql.list("SELECT " + PART_COLS + " FROM parts WHERE active ORDER BY cat, name");
    }

    public Map<String, Object> part(UUID id) {
        return sql.one("SELECT " + PART_COLS + " FROM parts WHERE id = :id", "id", id);
    }

    /** Jobs with their checklist, parts, labour, notes, photos and history. */
    public List<Map<String, Object>> jobs(String where, MapSqlParameterSource params) {
        List<Map<String, Object>> jobs = sql.list(JOB_SELECT.formatted(where), params);
        if (jobs.isEmpty()) return jobs;
        List<Object> ids = jobs.stream().map(j -> j.get("id")).toList();
        Map<Object, List<Map<String, Object>>> checklist = group(sql.list(
                "SELECT job_id, id, text AS t, done FROM job_checklist WHERE job_id IN (:ids) ORDER BY position", "ids", ids));
        Map<Object, List<Map<String, Object>>> parts = group(sql.list(
                "SELECT job_id, id, part_id AS \"partId\", part_name AS name, qty, price FROM job_parts WHERE job_id IN (:ids) ORDER BY created_at", "ids", ids));
        Map<Object, List<Map<String, Object>>> labour = group(sql.list(
                "SELECT job_id, id, description AS \"desc\", hours, rate FROM job_labour WHERE job_id IN (:ids) ORDER BY created_at", "ids", ids));
        Map<Object, List<Map<String, Object>>> notes = group(sql.list(
                "SELECT job_id, id, text, author, created_at AS at FROM job_notes WHERE job_id IN (:ids) ORDER BY created_at", "ids", ids));
        Map<Object, List<Map<String, Object>>> photos = group(sql.list(
                "SELECT job_id, id, '/api/photos/' || id AS url FROM job_photos WHERE job_id IN (:ids) ORDER BY created_at", "ids", ids));
        Map<Object, List<Map<String, Object>>> history = group(sql.list(
                "SELECT job_id, status AS s, author, at FROM job_history WHERE job_id IN (:ids) ORDER BY at", "ids", ids));
        for (Map<String, Object> j : jobs) {
            Object id = j.get("id");
            j.put("checklist", checklist.getOrDefault(id, List.of()));
            j.put("parts", parts.getOrDefault(id, List.of()));
            j.put("labour", labour.getOrDefault(id, List.of()));
            j.put("notes", notes.getOrDefault(id, List.of()));
            j.put("photos", photos.getOrDefault(id, List.of()));
            j.put("history", history.getOrDefault(id, List.of()));
        }
        return jobs;
    }

    public List<Map<String, Object>> allJobs() {
        return jobs("TRUE", new MapSqlParameterSource());
    }

    public Map<String, Object> job(UUID id) {
        List<Map<String, Object>> list = jobs("j.id = :id", new MapSqlParameterSource("id", id));
        return list.isEmpty() ? null : list.get(0);
    }

    public List<Map<String, Object>> invoices(String where, MapSqlParameterSource params) {
        List<Map<String, Object>> invs = sql.list("""
                SELECT id, no, job_id AS "jobId", date::text AS date, tax, discount, status, method, paid_at::text AS "paidAt"
                  FROM invoices WHERE %s ORDER BY no DESC""".formatted(where), params);
        if (invs.isEmpty()) return invs;
        List<Object> ids = invs.stream().map(i -> i.get("id")).toList();
        Map<Object, List<Map<String, Object>>> items = group(sql.list(
                "SELECT invoice_id AS job_id, description AS \"desc\", qty, price FROM invoice_items WHERE invoice_id IN (:ids) ORDER BY position", "ids", ids));
        for (Map<String, Object> i : invs) i.put("items", items.getOrDefault(i.get("id"), List.of()));
        return invs;
    }

    public List<Map<String, Object>> allInvoices() {
        return invoices("TRUE", new MapSqlParameterSource());
    }

    public Map<String, Object> invoice(UUID id) {
        List<Map<String, Object>> list = invoices("id = :id", new MapSqlParameterSource("id", id));
        return list.isEmpty() ? null : list.get(0);
    }

    /** Groups rows by their "job_id" column and removes that column. */
    private static Map<Object, List<Map<String, Object>>> group(List<Map<String, Object>> rows) {
        Map<Object, List<Map<String, Object>>> out = new HashMap<>();
        for (Map<String, Object> r : rows) {
            Map<String, Object> copy = new LinkedHashMap<>(r);
            Object key = copy.remove("job_id");
            out.computeIfAbsent(key, k -> new ArrayList<>()).add(copy);
        }
        return out;
    }
}
