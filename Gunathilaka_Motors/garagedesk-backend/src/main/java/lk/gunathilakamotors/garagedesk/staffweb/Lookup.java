package lk.gunathilakamotors.garagedesk.staffweb;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.common.Sql;

/** Adds customer, vehicle and technician names to job and invoice rows for the staff pages. */
@Component
public class Lookup {

    private final Sql sql;

    public Lookup(Sql sql) {
        this.sql = sql;
    }

    public List<Map<String, Object>> jobs(List<Map<String, Object>> jobs) {
        if (jobs.isEmpty()) return jobs;
        Map<Object, Map<String, Object>> c = byId(sql.list("SELECT id, name, phone FROM customers WHERE id IN (:ids)",
                "ids", jobs.stream().map(j -> j.get("customerId")).distinct().toList()));
        Map<Object, Map<String, Object>> v = byId(sql.list("SELECT id, reg, trim(make || ' ' || model) AS title FROM vehicles WHERE id IN (:ids)",
                "ids", jobs.stream().map(j -> j.get("vehicleId")).distinct().toList()));
        Map<Object, Map<String, Object>> t = byId(sql.list("SELECT id, name FROM technicians"));
        for (Map<String, Object> j : jobs) {
            Map<String, Object> cu = c.get(j.get("customerId")), ve = v.get(j.get("vehicleId")), te = t.get(j.get("techId"));
            j.put("customerName", cu == null ? "" : cu.get("name"));
            j.put("customerPhone", cu == null ? "" : cu.get("phone"));
            j.put("vehicleReg", ve == null ? "" : ve.get("reg"));
            j.put("vehicleTitle", ve == null ? "" : ve.get("title"));
            j.put("techName", te == null ? "Unassigned" : te.get("name"));
        }
        return jobs;
    }

    public Map<String, Object> job(Map<String, Object> job) {
        jobs(List.of(job));
        return job;
    }

    public List<Map<String, Object>> invoices(List<Map<String, Object>> invs) {
        if (invs.isEmpty()) return invs;
        List<Object> jobIds = invs.stream().map(i -> i.get("jobId")).filter(x -> x != null).distinct().toList();
        Map<Object, Map<String, Object>> j = jobIds.isEmpty() ? Map.of() : byId(sql.list("""
                SELECT j.id, j.no, c.name AS customer, c.phone, c.address, c.email, v.reg, trim(v.make || ' ' || v.model) AS title
                  FROM jobs j JOIN customers c ON c.id = j.customer_id JOIN vehicles v ON v.id = j.vehicle_id
                 WHERE j.id IN (:ids)""", "ids", jobIds));
        for (Map<String, Object> i : invs) {
            Map<String, Object> x = j.get(i.get("jobId"));
            i.put("jobNo", x == null ? null : x.get("no"));
            i.put("customerName", x == null ? "" : x.get("customer"));
            i.put("customerPhone", x == null ? "" : x.get("phone"));
            i.put("customerAddress", x == null ? "" : x.get("address"));
            i.put("vehicleReg", x == null ? "" : x.get("reg"));
            i.put("vehicleTitle", x == null ? "" : x.get("title"));
        }
        return invs;
    }

    static Map<Object, Map<String, Object>> byId(List<Map<String, Object>> rows) {
        Map<Object, Map<String, Object>> m = new HashMap<>();
        for (Map<String, Object> r : rows) m.put(r.get("id"), r);
        return m;
    }

    public static UUID uuid(Object o) {
        return o == null ? null : o instanceof UUID u ? u : UUID.fromString(o.toString());
    }
}
