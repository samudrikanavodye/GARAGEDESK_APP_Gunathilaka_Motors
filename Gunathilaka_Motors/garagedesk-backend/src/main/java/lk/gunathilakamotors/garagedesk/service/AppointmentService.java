package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;

/**
 * Appointments: customers request a time in the app, staff confirm it, offer another time or decline.
 * When the car arrives, the appointment becomes a job card.
 *
 *   Requested --confirm--> Confirmed --arrived--> Arrived (job card created)
 *   Requested --propose--> Proposed --customer accepts--> Confirmed
 *   Requested/Proposed --decline--> Declined        any open one --cancel--> Cancelled
 *   Confirmed --no-show--> NoShow
 */
@Service
public class AppointmentService {

    public static final List<String> OPEN = List.of("Requested", "Proposed", "Confirmed");
    public static final List<String> STATUSES = List.of("Requested", "Proposed", "Confirmed", "Arrived", "Declined", "Cancelled", "NoShow");

    static final String SELECT = """
            SELECT a.id, a.no, a.customer_id AS "customerId", a.vehicle_id AS "vehicleId", a.kind, a.service_type AS "serviceType",
                   a.date::text AS date, to_char(a.start_time, 'HH24:MI') AS start, a.minutes,
                   a.requested_date::text AS "requestedDate", to_char(a.requested_time, 'HH24:MI') AS "requestedTime",
                   a.status, a.customer_note AS "customerNote", a.staff_note AS "staffNote", a.source, a.job_id AS "jobId",
                   a.decided_by AS "decidedBy", a.created_at AS "createdAt", a.updated_at AS "updatedAt",
                   c.name AS "customerName", c.phone AS "customerPhone", c.email AS "customerEmail",
                   v.reg AS "vehicleReg", trim(v.make || ' ' || v.model) AS "vehicleTitle"
              FROM appointments a JOIN customers c ON c.id = a.customer_id JOIN vehicles v ON v.id = a.vehicle_id
             WHERE %s
             ORDER BY a.date, a.start_time, a.no""";

    private final Sql sql;
    private final BookingService booking;
    private final JobService jobs;
    private final MailService mail;
    private final AuditService audit;
    private final PushService push;

    public AppointmentService(Sql sql, BookingService booking, JobService jobs, MailService mail, AuditService audit,
            PushService push) {
        this.sql = sql;
        this.booking = booking;
        this.jobs = jobs;
        this.mail = mail;
        this.audit = audit;
        this.push = push;
    }

    /* ---------- reads ---------- */

    public List<Map<String, Object>> search(String status, LocalDate from, LocalDate to, UUID customerId) {
        List<String> where = new ArrayList<>(List.of("TRUE"));
        MapSqlParameterSource p = new MapSqlParameterSource();
        if ("open".equals(status)) where.add("a.status IN ('Requested', 'Proposed', 'Confirmed')");
        else if ("action".equals(status)) where.add("a.status = 'Requested'");
        else if (status != null && !status.isBlank()) {
            p.addValue("st", Check.oneOf(status, "status", STATUSES, true));
            where.add("a.status = :st");
        }
        if (from != null) { p.addValue("from", from); where.add("a.date >= :from"); }
        if (to != null) { p.addValue("to", to); where.add("a.date <= :to"); }
        if (customerId != null) { p.addValue("c", customerId); where.add("a.customer_id = :c"); }
        return sql.list(SELECT.formatted(String.join(" AND ", where)), p);
    }

    public Map<String, Object> get(UUID id) {
        List<Map<String, Object>> l = sql.list(SELECT.formatted("a.id = :id"), new MapSqlParameterSource("id", id));
        if (l.isEmpty()) throw ApiException.notFound("Appointment not found");
        return l.get(0);
    }

    /** Requests waiting for a decision, for badges. */
    public int waiting() {
        Integer n = sql.value("SELECT count(*)::int FROM appointments WHERE status = 'Requested'", Integer.class);
        return n == null ? 0 : n;
    }

    /* ---------- customer actions (customerId always comes from the signed-in account) ---------- */

    @Transactional
    public Map<String, Object> request(UUID customerId, UUID userId, Requests.AppointmentRequest b) {
        UUID owner = sql.value("SELECT customer_id FROM vehicles WHERE id = :v", UUID.class, "v", b.vehicleId());
        if (owner == null || !owner.equals(customerId)) throw ApiException.notFound("Vehicle not found");
        String kind = Check.oneOf(b.kind(), "Booking type", ServiceCatalog.APPOINTMENT_KINDS, true);
        String type = serviceType(kind, b.serviceType());
        LocalTime start = Check.time(b.start(), "Time");
        Map<String, Object> s = booking.settings();
        int limit = ((Number) s.get("maxOpenRequests")).intValue();
        Integer open = sql.value("""
                SELECT count(*)::int FROM appointments
                 WHERE customer_id = :c AND status IN ('Requested', 'Proposed', 'Confirmed') AND date >= :today""",
                Integer.class, "c", customerId, "today", booking.today());
        if (open != null && open >= limit)
            throw ApiException.conflict("You already have " + open + " open bookings. Cancel one or wait until they are done.");
        int minutes = ((Number) s.get("slotMinutes")).intValue();
        booking.checkBookable(b.date(), start, minutes, null);
        UUID id = sql.insert("""
                INSERT INTO appointments (id, customer_id, vehicle_id, kind, service_type, date, start_time, minutes,
                                          requested_date, requested_time, customer_note, source, created_by)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :c, :v, :k, :t, :d, :s, :m, :d, :s, :n, 'app', :u)
                RETURNING id""",
                "id", b.id(), "c", customerId, "v", b.vehicleId(), "k", kind, "t", type, "d", b.date(), "s", start,
                "m", minutes, "n", orEmpty(Check.text(b.note(), "Note", false, 1000)), "u", userId);
        Map<String, Object> a = get(id);
        push.toOffice("New booking request", summary(a), "appointment", id);
        return a;
    }

    @Transactional
    public Map<String, Object> customerCancel(UUID customerId, UUID id) {
        Map<String, Object> a = lockFor(customerId, id);
        if (!OPEN.contains(a.get("status"))) throw ApiException.conflict("This booking can no longer be cancelled");
        sql.update("UPDATE appointments SET status = 'Cancelled', decided_by = 'Customer', updated_at = now() WHERE id = :id", "id", id);
        Map<String, Object> out = get(id);
        push.toOffice("Booking cancelled by the customer", summary(out), "appointment", id);
        return out;
    }

    @Transactional
    public Map<String, Object> customerAccept(UUID customerId, UUID id) {
        Map<String, Object> a = lockFor(customerId, id);
        if (!"Proposed".equals(a.get("status"))) throw ApiException.conflict("There is no new time to accept");
        sql.update("UPDATE appointments SET status = 'Confirmed', updated_at = now() WHERE id = :id", "id", id);
        Map<String, Object> out = get(id);
        push.toOffice("Customer accepted the new time", summary(out), "appointment", id);
        return out;
    }

    private Map<String, Object> lockFor(UUID customerId, UUID id) {
        Map<String, Object> a = sql.one("SELECT customer_id, status FROM appointments WHERE id = :id FOR UPDATE", "id", id);
        if (a == null || !customerId.equals(a.get("customer_id"))) throw ApiException.notFound("Booking not found");
        return a;
    }

    /* ---------- staff actions ---------- */

    @Transactional
    public Map<String, Object> create(Requests.AppointmentCreate b, CurrentUser user) {
        UUID owner = sql.value("SELECT customer_id FROM vehicles WHERE id = :v", UUID.class, "v", b.vehicleId());
        if (owner == null) throw ApiException.notFound("Vehicle not found");
        if (!owner.equals(b.customerId())) throw ApiException.badRequest("That vehicle belongs to another customer");
        String kind = Check.oneOf(b.kind() == null || b.kind().isBlank() ? "Service" : b.kind(), "Booking type",
                ServiceCatalog.APPOINTMENT_KINDS, true);
        LocalTime start = Check.time(b.start(), "Time");
        int minutes = b.minutes() == null ? ((Number) booking.settings().get("slotMinutes")).intValue()
                : Check.integer(b.minutes(), "Length", 15, 720);
        UUID id = sql.insert("""
                INSERT INTO appointments (id, customer_id, vehicle_id, kind, service_type, date, start_time, minutes,
                                          requested_date, requested_time, status, staff_note, source, created_by, decided_by)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :c, :v, :k, :t, :d, :s, :m, :d, :s, 'Confirmed', :n,
                        'staff', :u, :by) RETURNING id""",
                "id", b.id(), "c", b.customerId(), "v", b.vehicleId(), "k", kind, "t", serviceType(kind, b.serviceType()),
                "d", b.date(), "s", start, "m", minutes, "n", orEmpty(Check.text(b.note(), "Note", false, 1000)),
                "u", user.id(), "by", user.name());
        audit.log(user.id(), user.name(), "appointment.create", "APT-" + get(id).get("no"));
        return get(id);
    }

    @Transactional
    public Map<String, Object> confirm(UUID id, Requests.AppointmentConfirm b, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!List.of("Requested", "Proposed").contains(a.get("status")))
            throw ApiException.conflict("Only requests waiting for an answer can be confirmed");
        Integer minutes = b == null || b.minutes() == null ? null : Check.integer(b.minutes(), "Length", 15, 720);
        sql.update("""
                UPDATE appointments SET status = 'Confirmed', minutes = COALESCE(CAST(:m AS smallint), minutes),
                       staff_note = :n, decided_by = :by, updated_at = now() WHERE id = :id""",
                "m", minutes, "n", note(b == null ? null : b.note()), "by", user.name(), "id", id);
        return decided(id, user, "confirm", "Your booking is confirmed");
    }

    @Transactional
    public Map<String, Object> propose(UUID id, Requests.AppointmentPropose b, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!List.of("Requested", "Proposed", "Confirmed").contains(a.get("status")))
            throw ApiException.conflict("This booking is closed");
        if (b.date().isBefore(booking.today())) throw ApiException.badRequest("Choose a date from today on");
        Integer minutes = b.minutes() == null ? null : Check.integer(b.minutes(), "Length", 15, 720);
        sql.update("""
                UPDATE appointments SET status = 'Proposed', date = :d, start_time = :s,
                       minutes = COALESCE(CAST(:m AS smallint), minutes), staff_note = :n, decided_by = :by, updated_at = now()
                 WHERE id = :id""",
                "d", b.date(), "s", Check.time(b.start(), "Time"), "m", minutes, "n", note(b.note()), "by", user.name(), "id", id);
        return decided(id, user, "propose", "The garage offered another time for your booking");
    }

    @Transactional
    public Map<String, Object> decline(UUID id, Requests.AppointmentNote b, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!List.of("Requested", "Proposed").contains(a.get("status"))) throw ApiException.conflict("Only open requests can be declined");
        sql.update("UPDATE appointments SET status = 'Declined', staff_note = :n, decided_by = :by, updated_at = now() WHERE id = :id",
                "n", note(b == null ? null : b.note()), "by", user.name(), "id", id);
        return decided(id, user, "decline", "Your booking request could not be accepted");
    }

    @Transactional
    public Map<String, Object> cancel(UUID id, Requests.AppointmentNote b, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!OPEN.contains(a.get("status"))) throw ApiException.conflict("This booking is already closed");
        sql.update("UPDATE appointments SET status = 'Cancelled', staff_note = :n, decided_by = :by, updated_at = now() WHERE id = :id",
                "n", note(b == null ? null : b.note()), "by", user.name(), "id", id);
        return decided(id, user, "cancel", "Your booking was cancelled by the garage");
    }

    @Transactional
    public Map<String, Object> noShow(UUID id, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!"Confirmed".equals(a.get("status"))) throw ApiException.conflict("Only confirmed bookings can be marked as no-show");
        sql.update("UPDATE appointments SET status = 'NoShow', decided_by = :by, updated_at = now() WHERE id = :id",
                "by", user.name(), "id", id);
        audit.log(user.id(), user.name(), "appointment.no-show", "APT-" + get(id).get("no"));
        return get(id);
    }

    /** The car is at the garage: open a job card from the booking. */
    @Transactional
    public Map<String, Object> arrived(UUID id, Requests.AppointmentArrived b, CurrentUser user) {
        Map<String, Object> a = lock(id);
        if (!List.of("Confirmed", "Requested", "Proposed").contains(a.get("status")))
            throw ApiException.conflict("This booking is closed");
        Map<String, Object> full = get(id);
        BigDecimal hours = BigDecimal.valueOf(((Number) full.get("minutes")).intValue())
                .divide(BigDecimal.valueOf(60), 2, RoundingMode.HALF_UP).min(BigDecimal.valueOf(12)).max(new BigDecimal("0.25"));
        String complaint = ((String) full.get("customerNote")).isBlank()
                ? "Booking APT-" + full.get("no") + ": " + full.get("kind")
                : "Booking APT-" + full.get("no") + ": " + full.get("customerNote");
        LocalDate today = booking.today();
        Map<String, Object> created = jobs.create(new Requests.JobCreate(null, (UUID) full.get("customerId"), null,
                (UUID) full.get("vehicleId"), null, (String) full.get("serviceType"), b == null ? null : b.techId(), today,
                LocalDate.parse((String) full.get("date")).equals(today) ? (String) full.get("start") : null, hours,
                b == null ? null : b.odoIn(), complaint), user);
        @SuppressWarnings("unchecked")
        Map<String, Object> job = (Map<String, Object>) created.get("job");
        sql.update("UPDATE appointments SET status = 'Arrived', job_id = :j, decided_by = :by, updated_at = now() WHERE id = :id",
                "j", job.get("id"), "by", user.name(), "id", id);
        audit.log(user.id(), user.name(), "appointment.arrived", "APT-" + full.get("no") + " -> JC-" + job.get("no"));
        created.put("appointment", get(id));
        return created;
    }

    private Map<String, Object> lock(UUID id) {
        Map<String, Object> a = sql.one("SELECT status FROM appointments WHERE id = :id FOR UPDATE", "id", id);
        if (a == null) throw ApiException.notFound("Appointment not found");
        return a;
    }

    private Map<String, Object> decided(UUID id, CurrentUser user, String action, String subject) {
        Map<String, Object> a = get(id);
        audit.log(user.id(), user.name(), "appointment." + action, "APT-" + a.get("no"));
        String email = (String) a.get("customerEmail");
        if (email != null && !email.isBlank()) {
            StringBuilder text = new StringBuilder("Hello " + a.get("customerName") + ",\n\n" + subject + ".\n\n")
                    .append("Vehicle: ").append(a.get("vehicleReg")).append("\n")
                    .append(a.get("kind")).append(" on ").append(a.get("date")).append(" at ").append(a.get("start")).append("\n");
            String note = (String) a.get("staffNote");
            if (note != null && !note.isBlank()) text.append("\nMessage from the garage: ").append(note).append("\n");
            text.append("\nOpen the app to see the details.\n");
            mail.send(email, subject, text.toString());
        }
        String note = (String) a.get("staffNote");
        push.toCustomer((UUID) a.get("customerId"), subject,
                a.get("vehicleReg") + " · " + a.get("kind") + " on " + a.get("date") + " at " + a.get("start")
                        + (note == null || note.isBlank() ? "" : "\n" + note),
                "appointment", id);
        return a;
    }

    /** One line for the office: "Ruwan Fernando · CAB-1234 · Service on 2026-12-15 at 10:00". */
    private static String summary(Map<String, Object> a) {
        return a.get("customerName") + " · " + a.get("vehicleReg") + " · " + a.get("kind")
                + " on " + a.get("date") + " at " + a.get("start");
    }

    private static String serviceType(String kind, String requested) {
        if (requested == null || requested.isBlank()) return ServiceCatalog.defaultTypeFor(kind);
        return Check.oneOf(requested, "Service type", ServiceCatalog.types(), true);
    }

    private static String note(String n) {
        return orEmpty(Check.text(n, "Note", false, 1000));
    }

    private static String orEmpty(String s) {
        return s == null ? "" : s;
    }
}
