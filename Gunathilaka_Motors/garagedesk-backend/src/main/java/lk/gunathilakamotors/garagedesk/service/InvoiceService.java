package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

/** Invoices are a snapshot of a job's parts and labour lines at the time of billing. */
@Service
public class InvoiceService {

    private final Sql sql;
    private final ReadModel read;
    private final JobService jobs;
    private final AuditService audit;

    public InvoiceService(Sql sql, ReadModel read, JobService jobs, AuditService audit) {
        this.sql = sql;
        this.read = read;
        this.jobs = jobs;
        this.audit = audit;
    }

    public List<Map<String, Object>> list(String status) {
        if (status == null || status.isBlank()) return read.allInvoices();
        Check.oneOf(status, "status", List.of("Unpaid", "Paid", "Void"), true);
        return read.invoices("status = :s", new MapSqlParameterSource("s", status));
    }

    public Map<String, Object> get(UUID id) {
        Map<String, Object> inv = read.invoice(id);
        if (inv == null) throw ApiException.notFound("Invoice not found");
        return inv;
    }

    @Transactional
    public Map<String, Object> createForJob(UUID jobId, UUID clientId, BigDecimal discount) {
        BigDecimal disc = discount == null ? BigDecimal.ZERO : discount;
        jobs.lock(jobId, true);
        List<Map<String, Object>> lines = sql.list("""
                SELECT part_name AS d, qty, price, 1 AS k, created_at FROM job_parts WHERE job_id = :j
                UNION ALL
                SELECT 'Labour: ' || description, hours, rate, 2, created_at FROM job_labour WHERE job_id = :j
                ORDER BY k, created_at""", "j", jobId);
        if (lines.isEmpty()) throw ApiException.conflict("Add parts or labour before creating an invoice");
        BigDecimal sub = BigDecimal.ZERO;
        for (Map<String, Object> l : lines) sub = sub.add(((BigDecimal) l.get("qty")).multiply((BigDecimal) l.get("price")));
        if (disc.compareTo(sub) > 0) throw ApiException.badRequest("Discount is larger than the subtotal");
        BigDecimal tax = sql.value("SELECT tax_rate FROM garage_settings WHERE id = 1", BigDecimal.class);

        UUID id = sql.insert("""
                INSERT INTO invoices (id, job_id, tax, discount)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :j, :t, :d) RETURNING id""",
                "id", clientId, "j", jobId, "t", tax, "d", disc);
        int pos = 0;
        for (Map<String, Object> l : lines)
            sql.update("INSERT INTO invoice_items (invoice_id, position, description, qty, price) VALUES (:i, :p, :d, :q, :pr)",
                    "i", id, "p", pos++, "d", l.get("d"), "q", l.get("qty"), "pr", l.get("price"));
        return Map.of("invoice", read.invoice(id), "job", read.job(jobId));
    }

    @Transactional
    public Map<String, Object> pay(UUID id, String method) {
        Check.oneOf(method, "Payment method", ServiceCatalog.PAYMENT_METHODS, true);
        int n = sql.update("UPDATE invoices SET status = 'Paid', method = :m, paid_at = current_date WHERE id = :id AND status = 'Unpaid'",
                "m", method, "id", id);
        if (n == 0) throw ApiException.conflict("Invoice is not unpaid (already paid or void)");
        return Map.of("invoice", read.invoice(id));
    }

    @Transactional
    public Map<String, Object> voidInvoice(UUID id, lk.gunathilakamotors.garagedesk.common.CurrentUser user) {
        Map<String, Object> inv = sql.one("SELECT status, job_id FROM invoices WHERE id = :id FOR UPDATE", "id", id);
        if (inv == null) throw ApiException.notFound("Invoice not found");
        if ("Void".equals(inv.get("status"))) throw ApiException.conflict("Invoice is already void");
        sql.update("UPDATE invoices SET status = 'Void' WHERE id = :id", "id", id);
        audit.log(user.id(), user.name(), "invoice.void", "INV-" + sql.value("SELECT no FROM invoices WHERE id = :id", Integer.class, "id", id));
        Map<String, Object> out = new HashMap<>();
        out.put("invoice", read.invoice(id));
        UUID jobId = (UUID) inv.get("job_id");
        if (jobId != null) out.put("job", read.job(jobId));
        return out;
    }
}
