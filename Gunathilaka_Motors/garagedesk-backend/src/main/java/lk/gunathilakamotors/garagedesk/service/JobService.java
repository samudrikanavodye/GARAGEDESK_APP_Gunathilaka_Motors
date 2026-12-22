package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

/** Job cards: booking, workflow, checklist, parts and labour lines, notes, photos, signature. */
@Service
public class JobService {

    static final Pattern DATA_URL = Pattern.compile("^data:(image/(?:jpeg|png|webp|gif));base64,([A-Za-z0-9+/=]+)$");

    private final Sql sql;
    private final ReadModel read;
    private final PeopleService people;
    private final StockService stock;
    private final AppProperties props;
    private final AuditService audit;
    private final MailService mail;
    private final PushService push;

    public JobService(Sql sql, ReadModel read, PeopleService people, StockService stock, AppProperties props,
            AuditService audit, MailService mail, PushService push) {
        this.sql = sql;
        this.read = read;
        this.people = people;
        this.stock = stock;
        this.props = props;
        this.audit = audit;
        this.mail = mail;
        this.push = push;
    }

    /* ---------- queries ---------- */

    public List<Map<String, Object>> search(String status, LocalDate date, LocalDate from, LocalDate to, UUID techId, String q) {
        List<String> where = new ArrayList<>(List.of("TRUE"));
        MapSqlParameterSource p = new MapSqlParameterSource();
        if ("open".equals(status)) where.add("j.status <> 'Delivered'");
        else if (status != null && !status.isBlank()) {
            p.addValue("status", Check.oneOf(status, "status", ServiceCatalog.STATUSES, true));
            where.add("j.status = :status");
        }
        if (date != null) { p.addValue("date", date); where.add("j.date = :date"); }
        if (from != null) { p.addValue("from", from); where.add("j.date >= :from"); }
        if (to != null) { p.addValue("to", to); where.add("j.date <= :to"); }
        if (techId != null) { p.addValue("tech", techId); where.add("j.technician_id = :tech"); }
        if (q != null && !q.isBlank()) {
            p.addValue("q", "%" + q.trim() + "%");
            where.add("""
                    (j.no::text ILIKE :q OR j.type ILIKE :q
                     OR EXISTS (SELECT 1 FROM vehicles v WHERE v.id = j.vehicle_id AND v.reg ILIKE :q)
                     OR EXISTS (SELECT 1 FROM customers c WHERE c.id = j.customer_id AND (c.name ILIKE :q OR c.phone ILIKE :q)))""");
        }
        return read.jobs(String.join(" AND ", where), p);
    }

    public Map<String, Object> get(UUID id) {
        Map<String, Object> j = read.job(id);
        if (j == null) throw ApiException.notFound("Job card not found");
        return j;
    }

    /* ---------- create / update / delete ---------- */

    @Transactional
    public Map<String, Object> create(Requests.JobCreate b, CurrentUser user) {
        UUID customerId = b.newCustomer() != null ? people.insertCustomer(b.newCustomer()) : b.customerId();
        if (customerId == null) throw ApiException.badRequest("customerId is required");
        UUID vehicleId = b.newVehicle() != null ? people.insertVehicle(customerId, b.newVehicle(), b.odoIn()) : b.vehicleId();
        if (vehicleId == null) throw ApiException.badRequest("vehicleId is required");
        Map<String, Object> v = sql.one("SELECT customer_id, odo FROM vehicles WHERE id = :id", "id", vehicleId);
        if (v == null) throw ApiException.notFound("Vehicle not found");
        if (!customerId.equals(v.get("customer_id"))) throw ApiException.badRequest("That vehicle belongs to another customer");

        String type = Check.oneOf(b.type(), "Service type", ServiceCatalog.types(), true);
        if (b.date() == null) throw ApiException.badRequest("Date is required");
        LocalTime start = b.start() == null ? LocalTime.of(9, 0) : Check.time(b.start(), "Start");
        BigDecimal hours = b.hours() == null ? BigDecimal.ONE : Check.number(b.hours(), "Hours", true, 0.25, 12);
        int odoIn = b.odoIn() == null ? 0 : Check.integer(b.odoIn(), "Odometer", 0, 5_000_000);
        if (b.techId() != null && read.technician(b.techId()) == null) throw ApiException.notFound("Technician not found");

        UUID id = sql.insert("""
                INSERT INTO jobs (id, customer_id, vehicle_id, technician_id, type, date, start_time, hours, odo_in, complaint, created_by)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :c, :v, CAST(:t AS uuid), :type, :date, :start, :hours, :odo,
                        :complaint, :by) RETURNING id""",
                "id", b.id(),
                "c", customerId, "v", vehicleId, "t", b.techId(), "type", type, "date", b.date(), "start", start,
                "hours", hours, "odo", odoIn, "complaint", orEmpty(Check.text(b.complaint(), "Complaint", false, 2000)), "by", user.id());
        insertChecklist(id, type);
        sql.update("INSERT INTO job_history (job_id, status, author) VALUES (:j, 'Booked', :a)", "j", id, "a", user.name());
        int currentOdo = ((Number) v.get("odo")).intValue();
        if (odoIn > currentOdo) sql.update("UPDATE vehicles SET odo = :o WHERE id = :id", "o", odoIn, "id", vehicleId);

        Map<String, Object> out = new HashMap<>();
        out.put("job", read.job(id));
        out.put("customer", read.customer(customerId));
        out.put("vehicle", read.vehicle(vehicleId));
        return out;
    }

    /** Partial update. Fields not present in the body are left unchanged; "techId": null unassigns. */
    @Transactional
    public Map<String, Object> update(UUID id, Map<String, Object> b) {
        Map<String, Object> cur = sql.one("SELECT type, vehicle_id FROM jobs WHERE id = :id FOR UPDATE", "id", id);
        if (cur == null) throw ApiException.notFound("Job card not found");
        Map<String, Object> c = Sql.cols();
        if (b.containsKey("type")) c.put("type", Check.oneOf(str(b.get("type")), "Service type", ServiceCatalog.types(), true));
        if (b.containsKey("techId")) {
            UUID t = Check.uuid(b.get("techId"), "techId");
            if (t != null && read.technician(t) == null) throw ApiException.notFound("Technician not found");
            c.put("technician_id", t);
        }
        if (b.containsKey("date")) {
            try {
                c.put("date", LocalDate.parse(str(b.get("date"))));
            } catch (Exception e) {
                throw ApiException.badRequest("Date must be YYYY-MM-DD");
            }
        }
        if (b.containsKey("start")) c.put("start_time", Check.time(str(b.get("start")), "Start"));
        if (b.containsKey("hours")) c.put("hours", Check.number(dec(b.get("hours"), "Hours"), "Hours", true, 0.25, 12));
        if (b.containsKey("odoIn")) {
            BigDecimal o = dec(b.get("odoIn"), "Odometer");
            c.put("odo_in", o == null ? 0 : Check.integer(o.intValue(), "Odometer", 0, 5_000_000));
        }
        if (b.containsKey("complaint")) c.put("complaint", orEmpty(Check.text(str(b.get("complaint")), "Complaint", false, 2000)));
        if (b.containsKey("vehicleId") && b.get("vehicleId") != null) {
            UUID vid = Check.uuid(b.get("vehicleId"), "vehicleId");
            if (!vid.equals(cur.get("vehicle_id"))) {
                Object owner = sql.value("SELECT customer_id FROM vehicles WHERE id = :id", UUID.class, "id", vid);
                if (owner == null) throw ApiException.notFound("Vehicle not found");
                c.put("vehicle_id", vid);
                c.put("customer_id", owner);
            }
        }
        // technician_id may be null (unassign) — patch() writes it as SET technician_id = :technician_id
        sql.patch("jobs", id, c, true);

        String newType = (String) c.get("type");
        if (newType != null && !newType.equals(cur.get("type"))) {
            Integer done = sql.value("SELECT count(*)::int FROM job_checklist WHERE job_id = :id AND done", Integer.class, "id", id);
            if (done == null || done == 0) {
                sql.update("DELETE FROM job_checklist WHERE job_id = :id", "id", id);
                insertChecklist(id, newType);
            }
        }
        return Map.of("job", read.job(id));
    }

    @Transactional
    public Map<String, Object> delete(UUID id, CurrentUser user) {
        Map<String, Object> j = lock(id, false);
        Integer invNo = sql.value("SELECT no FROM invoices WHERE job_id = :id AND status <> 'Void'", Integer.class, "id", id);
        if (invNo != null) throw ApiException.conflict("Invoice INV-" + invNo + " exists for this job. Void it first.");
        List<Map<String, Object>> lines = sql.list("SELECT part_id, qty FROM job_parts WHERE job_id = :id AND part_id IS NOT NULL", "id", id);
        for (Map<String, Object> l : lines) {
            sql.update("UPDATE parts SET stock = stock + :q WHERE id = :p", "q", l.get("qty"), "p", l.get("part_id"));
            stock.movement((UUID) l.get("part_id"), (BigDecimal) l.get("qty"), "Returned: JC-" + j.get("no") + " deleted", null, user.name());
        }
        sql.update("DELETE FROM jobs WHERE id = :id", "id", id);
        audit.log(user.id(), user.name(), "job.delete", "JC-" + j.get("no"));
        List<Map<String, Object>> parts = new ArrayList<>();
        for (Map<String, Object> l : lines) parts.add(read.part((UUID) l.get("part_id")));
        return Map.of("deleted", id, "parts", parts);
    }

    /* ---------- workflow ---------- */

    @Transactional
    public Map<String, Object> changeStatus(UUID id, String status, CurrentUser user) {
        Check.oneOf(status, "status", ServiceCatalog.STATUSES, true);
        if ("Delivered".equals(status) && user.isTechnician())
            throw ApiException.forbidden("Only the office can hand over a vehicle");
        Map<String, Object> j = lock(id, false);
        if ("Delivered".equals(j.get("status")) && !user.isOwner())
            throw ApiException.conflict("This job is closed. Only the owner can reopen it.");
        if (status.equals(j.get("status"))) throw ApiException.conflict("Job is already " + status);
        sql.update("UPDATE jobs SET status = :s, updated_at = now() WHERE id = :id", "s", status, "id", id);
        sql.update("INSERT INTO job_history (job_id, status, author) VALUES (:j, :s, :a)", "j", id, "s", status, "a", user.name());
        Map<String, Object> out = new HashMap<>();
        int odoIn = ((Number) j.get("odo_in")).intValue();
        if ("Delivered".equals(status) && odoIn > 0) {
            sql.update("UPDATE vehicles SET odo = GREATEST(odo, :o) WHERE id = :v", "o", odoIn, "v", j.get("vehicle_id"));
            out.put("vehicle", read.vehicle((UUID) j.get("vehicle_id")));
        }
        if ("Ready".equals(status)) notifyReady(id);
        out.put("job", read.job(id));
        return out;
    }

    /** Tells a customer who has an app account (email and push) that the vehicle is ready to collect. */
    private void notifyReady(UUID jobId) {
        Map<String, Object> r = sql.one("""
                SELECT u.email, c.id AS customer_id, c.name, v.reg, j.no FROM jobs j
                  JOIN customers c ON c.id = j.customer_id JOIN vehicles v ON v.id = j.vehicle_id
                  JOIN users u ON u.customer_id = c.id AND u.active
                 WHERE j.id = :id""", "id", jobId);
        if (r == null) return;
        String garage = sql.value("SELECT name FROM garage_settings WHERE id = 1", String.class);
        mail.send((String) r.get("email"), "Your vehicle " + r.get("reg") + " is ready",
                "Hello " + r.get("name") + ",\n\nYour vehicle " + r.get("reg") + " (job JC-" + r.get("no") + ") is ready to collect"
                        + (garage == null ? "" : " at " + garage) + ".\n\nThank you.\n");
        push.toCustomer((UUID) r.get("customer_id"), "Your vehicle " + r.get("reg") + " is ready",
                "Job JC-" + r.get("no") + " is done. You can collect it" + (garage == null ? "" : " at " + garage) + ".",
                "job", jobId);
    }

    @Transactional
    public Map<String, Object> toggleChecklist(UUID jobId, String item, boolean done) {
        // The item is its position (0, 1, 2 ...) or its id. Phones use the position: it is the same
        // on the phone and the server, even for a job that was booked offline.
        int n;
        if (item != null && item.matches("\\d{1,3}")) {
            n = sql.update("""
                    UPDATE job_checklist SET done = :d, done_at = CASE WHEN :d THEN now() ELSE NULL END
                     WHERE position = :pos AND job_id = :job""", "d", done, "pos", Integer.parseInt(item), "job", jobId);
        } else {
            n = sql.update("""
                    UPDATE job_checklist SET done = :d, done_at = CASE WHEN :d THEN now() ELSE NULL END
                     WHERE id = :item AND job_id = :job""", "d", done, "item", Check.uuid(item, "Checklist item"), "job", jobId);
        }
        if (n == 0) throw ApiException.notFound("Checklist item not found");
        touch(jobId);
        return Map.of("job", read.job(jobId));
    }

    /* ---------- parts & labour ---------- */

    @Transactional
    public Map<String, Object> addPart(UUID jobId, Requests.PartLine b, CurrentUser user) {
        Map<String, Object> j = lock(jobId, true);
        Map<String, Object> p = sql.one("SELECT id, name, unit, stock, price FROM parts WHERE id = :id AND active FOR UPDATE", "id", b.partId());
        if (p == null) throw ApiException.notFound("Part not found");
        BigDecimal inStock = (BigDecimal) p.get("stock");
        if (inStock.compareTo(b.qty()) < 0)
            throw ApiException.conflict("Only " + inStock.stripTrailingZeros().toPlainString() + " " + p.get("unit") + " of " + p.get("name") + " in stock");
        // Technicians always bill the catalogue price; the office may override it.
        BigDecimal price = user.isTechnician() || b.price() == null ? (BigDecimal) p.get("price") : b.price();
        sql.update("""
                INSERT INTO job_parts (id, job_id, part_id, part_name, qty, price)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :j, :p, :n, :q, :pr)""",
                "id", b.id(), "j", jobId, "p", b.partId(), "n", p.get("name"), "q", b.qty(), "pr", price);
        sql.update("UPDATE parts SET stock = stock - :q WHERE id = :p", "q", b.qty(), "p", b.partId());
        stock.movement(b.partId(), b.qty().negate(), "Used on JC-" + j.get("no"), jobId, user.name());
        touch(jobId);
        return Map.of("job", read.job(jobId), "part", read.part(b.partId()));
    }

    @Transactional
    public Map<String, Object> removePart(UUID jobId, UUID lineId, CurrentUser user) {
        Map<String, Object> j = lock(jobId, true);
        Map<String, Object> l = sql.one("DELETE FROM job_parts WHERE id = :id AND job_id = :j RETURNING part_id, qty", "id", lineId, "j", jobId);
        if (l == null) throw ApiException.notFound("Part line not found");
        Map<String, Object> out = new HashMap<>();
        UUID partId = (UUID) l.get("part_id");
        if (partId != null) {
            sql.update("UPDATE parts SET stock = stock + :q WHERE id = :p", "q", l.get("qty"), "p", partId);
            stock.movement(partId, (BigDecimal) l.get("qty"), "Returned from JC-" + j.get("no"), jobId, user.name());
            out.put("part", read.part(partId));
        }
        touch(jobId);
        out.put("job", read.job(jobId));
        return out;
    }

    @Transactional
    public Map<String, Object> addLabour(UUID jobId, Requests.LabourLine b, CurrentUser user) {
        lock(jobId, true);
        BigDecimal standard = sql.value("SELECT labour_rate FROM garage_settings WHERE id = 1", BigDecimal.class);
        BigDecimal rate = user.isTechnician() || b.rate() == null ? standard : b.rate();
        sql.update("""
                INSERT INTO job_labour (id, job_id, description, hours, rate)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :j, :d, :h, :r)""",
                "id", b.id(), "j", jobId, "d", Check.required(b.desc(), "Description"), "h", b.hours(), "r", rate);
        touch(jobId);
        return Map.of("job", read.job(jobId));
    }

    @Transactional
    public Map<String, Object> removeLabour(UUID jobId, UUID lineId) {
        lock(jobId, true);
        int n = sql.update("DELETE FROM job_labour WHERE id = :id AND job_id = :j", "id", lineId, "j", jobId);
        if (n == 0) throw ApiException.notFound("Labour line not found");
        touch(jobId);
        return Map.of("job", read.job(jobId));
    }

    /* ---------- notes, photos, signature ---------- */

    @Transactional
    public Map<String, Object> addNote(UUID jobId, UUID clientId, String text, CurrentUser user) {
        lock(jobId, false);
        sql.update("""
                INSERT INTO job_notes (id, job_id, text, author)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :j, :t, :a)""",
                "id", clientId, "j", jobId, "t", text.trim(), "a", user.name());
        touch(jobId);
        return Map.of("job", read.job(jobId));
    }

    @Transactional
    public Map<String, Object> addPhoto(UUID jobId, UUID clientId, String dataUrl) {
        Matcher m = DATA_URL.matcher(dataUrl == null ? "" : dataUrl);
        if (!m.matches()) throw ApiException.badRequest("Send the photo as a base64 image data URL");
        byte[] data = Base64.getDecoder().decode(m.group(2));
        if (data.length > props.maxPhotoBytes()) throw new ApiException(HttpStatus.PAYLOAD_TOO_LARGE, "Photo is larger than 5 MB");
        lock(jobId, false);
        sql.update("""
                INSERT INTO job_photos (id, job_id, mime, data)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :j, :m, :d)""",
                "id", clientId, "j", jobId, "m", m.group(1), "d", data);
        touch(jobId);
        return Map.of("job", read.job(jobId));
    }

    @Transactional
    public Map<String, Object> removePhoto(UUID jobId, UUID photoId) {
        int n = sql.update("DELETE FROM job_photos WHERE id = :id AND job_id = :j", "id", photoId, "j", jobId);
        if (n == 0) throw ApiException.notFound("Photo not found");
        return Map.of("job", read.job(jobId));
    }

    public Map<String, Object> photo(UUID photoId) {
        Map<String, Object> p = sql.one("SELECT mime, data FROM job_photos WHERE id = :id", "id", photoId);
        if (p == null) throw ApiException.notFound("Photo not found");
        return p;
    }

    @Transactional
    public Map<String, Object> setSignature(UUID jobId, String dataUrl, CurrentUser user) {
        String sig = dataUrl == null || dataUrl.isBlank() ? null : dataUrl;
        if (sig != null && !DATA_URL.matcher(sig).matches()) throw ApiException.badRequest("Signature must be an image data URL");
        if (sig != null && sig.length() > 400_000) throw new ApiException(HttpStatus.PAYLOAD_TOO_LARGE, "Signature image is too large");
        lock(jobId, false);
        if (sig == null) {
            sql.update("UPDATE jobs SET signature = NULL, signed_at = NULL, updated_at = now() WHERE id = :id", "id", jobId);
        } else {
            sql.update("UPDATE jobs SET signature = :s, signed_at = now(), updated_at = now() WHERE id = :id", "s", sig, "id", jobId);
            sql.update("INSERT INTO job_notes (job_id, text, author) VALUES (:j, 'Customer signed off.', :a)", "j", jobId, "a", user.name());
        }
        return Map.of("job", read.job(jobId));
    }

    /* ---------- helpers ---------- */

    /** Locks the job row. With lines=true, refuses when a live invoice freezes the billing lines. */
    Map<String, Object> lock(UUID jobId, boolean lines) {
        Map<String, Object> j = sql.one("""
                SELECT id, no, status, vehicle_id, odo_in, technician_id FROM jobs WHERE id = :id FOR UPDATE""", "id", jobId);
        if (j == null) throw ApiException.notFound("Job card not found");
        if (lines) {
            Integer invNo = sql.value("SELECT no FROM invoices WHERE job_id = :id AND status <> 'Void'", Integer.class, "id", jobId);
            if (invNo != null)
                throw ApiException.conflict("Invoice INV-" + invNo + " is already issued. Void it to change parts or labour.");
        }
        return j;
    }

    private void touch(UUID jobId) {
        sql.update("UPDATE jobs SET updated_at = now() WHERE id = :id", "id", jobId);
    }

    private void insertChecklist(UUID jobId, String type) {
        List<String> items = ServiceCatalog.CHECKLISTS.get(type);
        for (int i = 0; i < items.size(); i++)
            sql.update("INSERT INTO job_checklist (job_id, position, text) VALUES (:j, :p, :t)", "j", jobId, "p", i, "t", items.get(i));
    }

    private static String str(Object o) {
        return o == null ? null : o.toString();
    }

    private static BigDecimal dec(Object o, String name) {
        if (o == null || o.toString().isBlank()) return null;
        try {
            return new BigDecimal(o.toString());
        } catch (NumberFormatException e) {
            throw ApiException.badRequest(name + " must be a number");
        }
    }

    private static String orEmpty(String s) {
        return s == null ? "" : s;
    }
}
