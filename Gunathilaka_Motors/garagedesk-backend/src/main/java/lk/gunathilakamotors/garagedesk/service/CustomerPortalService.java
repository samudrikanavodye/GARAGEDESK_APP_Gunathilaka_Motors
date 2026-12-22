package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

/**
 * Everything a customer does in the mobile app. Every method takes the signed-in user's id and looks up
 * their customer record itself, so a customer can only ever see and change their own data.
 */
@Service
public class CustomerPortalService {

    private final Sql sql;
    private final PasswordEncoder passwords;
    private final AuthService auth;
    private final ReadModel read;
    private final PeopleService people;
    private final BookingService booking;
    private final AuditService audit;

    public CustomerPortalService(Sql sql, PasswordEncoder passwords, AuthService auth, ReadModel read, PeopleService people,
            BookingService booking, AuditService audit) {
        this.sql = sql;
        this.passwords = passwords;
        this.auth = auth;
        this.read = read;
        this.people = people;
        this.booking = booking;
        this.audit = audit;
    }

    /** The customer record of a signed-in customer account. */
    public UUID customerOf(UUID userId) {
        UUID c = sql.value("SELECT customer_id FROM users WHERE id = :id AND active AND role = 'customer'", UUID.class, "id", userId);
        if (c == null) throw ApiException.unauthorized("Account no longer active");
        return c;
    }

    /* ---------- account ---------- */

    @Transactional
    public Map<String, Object> register(Requests.CustomerRegister b) {
        String email = Check.text(b.email(), "Email", true, 200).toLowerCase(Locale.ROOT);
        if (!email.matches("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")) throw ApiException.badRequest("Email address is not valid");
        String phone = Check.text(b.phone(), "Phone number", true, 30);
        if (!phone.matches("^[+0-9 ()-]{7,30}$")) throw ApiException.badRequest("Phone number is not valid");
        AuthService.checkPassword(b.password());
        if (sql.value("SELECT true FROM users WHERE lower(email) = :e", Boolean.class, "e", email) != null)
            throw ApiException.conflict("An account with this email already exists. Sign in, or use \"Forgot password\".");
        UUID customerId = people.insertCustomer(new Requests.Customer(null, b.name(), phone, email, null));
        UUID userId = sql.insert("""
                INSERT INTO users (email, name, role, password_hash, customer_id)
                VALUES (:e, :n, 'customer', :h, :c) RETURNING id""",
                "e", email, "n", Check.text(b.name(), "Name", true, 120), "h", passwords.encode(b.password()), "c", customerId);
        return auth.issue(userId);
    }

    public Map<String, Object> me(UUID userId) {
        UUID c = customerOf(userId);
        Map<String, Object> out = new LinkedHashMap<>(read.customer(c));
        out.put("userId", userId);
        return out;
    }

    @Transactional
    public Map<String, Object> updateProfile(UUID userId, Requests.CustomerProfile b) {
        UUID c = customerOf(userId);
        if (b.phone() != null && !b.phone().isBlank() && !b.phone().trim().matches("^[+0-9 ()-]{7,30}$"))
            throw ApiException.badRequest("Phone number is not valid");
        people.updateCustomer(c, new Requests.Customer(null, b.name(), b.phone(), null, b.address()));
        if (b.name() != null && !b.name().isBlank())
            sql.update("UPDATE users SET name = :n WHERE id = :id", "n", Check.text(b.name(), "Name", true, 120), "id", userId);
        return me(userId);
    }

    @Transactional
    public Map<String, Object> changePassword(UUID userId, Requests.PasswordChange b) {
        String hash = sql.value("SELECT password_hash FROM users WHERE id = :id AND active", String.class, "id", userId);
        if (hash == null || !passwords.matches(b.current(), hash)) throw ApiException.badRequest("Current password is incorrect");
        sql.update("UPDATE users SET password_hash = :h, token_version = token_version + 1 WHERE id = :id",
                "h", passwords.encode(AuthService.checkPassword(b.password())), "id", userId);
        return auth.issue(userId);
    }

    /**
     * Deletes the sign-in account and cancels open bookings. The garage keeps its service and invoice
     * records of the vehicles (business records); the customer's contact details on them stay with the garage.
     */
    @Transactional
    public Map<String, Object> deleteAccount(UUID userId, String password) {
        String hash = sql.value("SELECT password_hash FROM users WHERE id = :id AND active", String.class, "id", userId);
        if (hash == null || !passwords.matches(password, hash)) throw ApiException.badRequest("Password is incorrect");
        UUID c = customerOf(userId);
        sql.update("""
                UPDATE appointments SET status = 'Cancelled', decided_by = 'Customer (account deleted)', updated_at = now()
                 WHERE customer_id = :c AND status IN ('Requested', 'Proposed', 'Confirmed')""", "c", c);
        sql.update("DELETE FROM users WHERE id = :id", "id", userId);
        audit.log(null, "customer " + c, "customer.account-deleted", "");
        return Map.of("deleted", true);
    }

    /* ---------- vehicles ---------- */

    public List<Map<String, Object>> vehicles(UUID userId) {
        return read.vehiclesOf(customerOf(userId));
    }

    @Transactional
    public Map<String, Object> addVehicle(UUID userId, Requests.CustomerVehicle b) {
        UUID c = customerOf(userId);
        Integer n = sql.value("SELECT count(*)::int FROM vehicles WHERE customer_id = :c", Integer.class, "c", c);
        if (n != null && n >= 20) throw ApiException.conflict("You can add up to 20 vehicles");
        String reg = Check.text(b.reg(), "Registration no.", true, 20).toUpperCase(Locale.ROOT);
        if (sql.value("SELECT true FROM vehicles WHERE upper(reg) = :r", Boolean.class, "r", reg) != null)
            throw ApiException.conflict("This vehicle is already registered at the garage. Please call the garage to add it to your account.");
        return read.vehicle(people.insertVehicle(c,
                new Requests.Vehicle(b.id(), c, reg, b.make(), b.model(), b.year(), b.fuel(), b.odo()), null));
    }

    @Transactional
    public Map<String, Object> updateVehicle(UUID userId, UUID vehicleId, Requests.CustomerVehicle b) {
        UUID c = customerOf(userId);
        UUID owner = sql.value("SELECT customer_id FROM vehicles WHERE id = :v", UUID.class, "v", vehicleId);
        if (owner == null || !owner.equals(c)) throw ApiException.notFound("Vehicle not found");
        // The plate cannot be changed by the customer: it identifies the vehicle's service history.
        people.updateVehicle(vehicleId, new Requests.Vehicle(null, null, null, b.make(), b.model(), b.year(), b.fuel(), b.odo()));
        return read.vehicle(vehicleId);
    }

    /* ---------- service history ---------- */

    /** The customer's job cards: status and history, no internal notes, photos or cost prices. */
    public List<Map<String, Object>> jobs(UUID userId) {
        UUID c = customerOf(userId);
        List<Map<String, Object>> jobs = read.jobs("j.customer_id = :c", new MapSqlParameterSource("c", c));
        for (Map<String, Object> j : jobs) {
            j.remove("notes");
            j.remove("photos");
            j.remove("signature");
            j.remove("techId");
            BigDecimal total = BigDecimal.ZERO;
            @SuppressWarnings("unchecked") List<Map<String, Object>> parts = (List<Map<String, Object>>) j.get("parts");
            @SuppressWarnings("unchecked") List<Map<String, Object>> labour = (List<Map<String, Object>>) j.get("labour");
            for (Map<String, Object> p : parts) total = total.add(dec(p.get("qty")).multiply(dec(p.get("price"))));
            for (Map<String, Object> l : labour) total = total.add(dec(l.get("hours")).multiply(dec(l.get("rate"))));
            j.put("estimate", total);
        }
        return jobs;
    }

    public List<Map<String, Object>> invoices(UUID userId) {
        UUID c = customerOf(userId);
        return read.invoices("job_id IN (SELECT id FROM jobs WHERE customer_id = :c) AND status <> 'Void'",
                new MapSqlParameterSource("c", c));
    }

    /** Public garage details for the app's start screen and booking form. */
    public Map<String, Object> garage() {
        Map<String, Object> s = read.settings();
        Map<String, Object> out = new LinkedHashMap<>();
        Map<String, Object> b = booking.settings();
        if (s != null) {
            for (String k : List.of("name", "tagline", "address", "phone", "email", "taxRate")) out.put(k, s.get(k));
        }
        out.put("bookingsEnabled", b.get("enabled"));
        out.put("slotMinutes", b.get("slotMinutes"));
        out.put("daysAhead", b.get("daysAhead"));
        out.put("leadHours", b.get("leadHours"));
        out.put("hours", b.get("hours"));
        out.put("closedDates", b.get("closedDates"));
        out.put("kinds", ServiceCatalog.APPOINTMENT_KINDS);
        out.put("serviceTypes", ServiceCatalog.types());
        out.put("today", booking.today().toString());
        return out;
    }

    private static BigDecimal dec(Object o) {
        return o instanceof BigDecimal d ? d : o == null ? BigDecimal.ZERO : new BigDecimal(o.toString());
    }
}
