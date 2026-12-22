package lk.gunathilakamotors.garagedesk.service;

import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;

/** Customers, vehicles and technicians. */
@Service
public class PeopleService {

    private final Sql sql;
    private final ReadModel read;

    public PeopleService(Sql sql, ReadModel read) {
        this.sql = sql;
        this.read = read;
    }

    /* ---------- customers ---------- */

    public UUID insertCustomer(Requests.Customer b) {
        if (b == null) throw ApiException.badRequest("Customer details are required");
        return sql.insert("""
                INSERT INTO customers (id, name, phone, email, address)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :name, :phone, :email, :address) RETURNING id""",
                "id", b.id(),
                "name", Check.required(b.name(), "Customer name"),
                "phone", Check.required(b.phone(), "Phone"),
                "email", orEmpty(Check.text(b.email(), "Email")),
                "address", orEmpty(Check.text(b.address(), "Address")));
    }

    @Transactional
    public Map<String, Object> createCustomer(Requests.Customer b) {
        return read.customer(insertCustomer(b));
    }

    @Transactional
    public Map<String, Object> updateCustomer(UUID id, Requests.Customer b) {
        Map<String, Object> c = Sql.cols();
        putIf(c, "name", Check.text(b.name(), "Name"));
        putIf(c, "phone", Check.text(b.phone(), "Phone"));
        putIf(c, "email", Check.text(b.email(), "Email"));
        putIf(c, "address", Check.text(b.address(), "Address"));
        if (read.customer(id) == null) throw ApiException.notFound("Customer not found");
        sql.patch("customers", id, c, false);
        return read.customer(id);
    }

    @Transactional
    public void deleteCustomer(UUID id) {
        Integer n = sql.value("SELECT count(*)::int FROM jobs WHERE customer_id = :id", Integer.class, "id", id);
        if (n != null && n > 0) throw ApiException.conflict("This customer has job cards and cannot be deleted");
        sql.update("DELETE FROM customers WHERE id = :id", "id", id);
    }

    /**
     * Moves everything of one customer record into another and deletes the first. Used when a customer who
     * already has a service history signs up in the app (the app creates a new record).
     */
    @Transactional
    public Map<String, Object> mergeCustomer(UUID from, UUID into) {
        if (from.equals(into)) throw ApiException.badRequest("Choose a different customer");
        if (read.customer(from) == null || read.customer(into) == null) throw ApiException.notFound("Customer not found");
        Integer accounts = sql.value("SELECT count(*)::int FROM users WHERE customer_id IN (:a, :b)", Integer.class, "a", from, "b", into);
        if (accounts != null && accounts > 1) throw ApiException.conflict("Both customers have app accounts. Keep them separate.");
        sql.update("UPDATE vehicles SET customer_id = :into WHERE customer_id = :from", "into", into, "from", from);
        sql.update("UPDATE jobs SET customer_id = :into WHERE customer_id = :from", "into", into, "from", from);
        sql.update("UPDATE appointments SET customer_id = :into WHERE customer_id = :from", "into", into, "from", from);
        sql.update("UPDATE users SET customer_id = :into WHERE customer_id = :from", "into", into, "from", from);
        // Keep contact details the kept record lacks
        sql.update("""
                UPDATE customers t SET email = CASE WHEN t.email = '' THEN f.email ELSE t.email END,
                                       address = CASE WHEN t.address = '' THEN f.address ELSE t.address END
                  FROM customers f WHERE t.id = :into AND f.id = :from""", "into", into, "from", from);
        sql.update("DELETE FROM customers WHERE id = :from", "from", from);
        return read.customer(into);
    }

    /* ---------- vehicles ---------- */

    public UUID insertVehicle(UUID customerId, Requests.Vehicle b, Integer odoOverride) {
        if (b == null) throw ApiException.badRequest("Vehicle details are required");
        Integer odo = odoOverride != null ? odoOverride : b.odo();
        return sql.insert("""
                INSERT INTO vehicles (id, customer_id, reg, make, model, year, fuel, odo)
                VALUES (COALESCE(CAST(:id AS uuid), gen_random_uuid()), :c, :reg, :make, :model, :year, :fuel, :odo) RETURNING id""",
                "id", b.id(),
                "c", customerId,
                "reg", Check.text(b.reg(), "Registration no.", true, 20).toUpperCase(),
                "make", orEmpty(Check.text(b.make(), "Make")),
                "model", orEmpty(Check.text(b.model(), "Model")),
                "year", Check.integer(b.year(), "Year", 1950, 2030),
                "fuel", b.fuel() == null || b.fuel().isBlank() ? "Petrol" : Check.oneOf(b.fuel(), "Fuel", ServiceCatalog.FUELS, true),
                "odo", odo == null ? 0 : Check.integer(odo, "Odometer", 0, 5_000_000));
    }

    @Transactional
    public Map<String, Object> createVehicle(Requests.Vehicle b) {
        if (b.customerId() == null) throw ApiException.badRequest("customerId is required");
        if (read.customer(b.customerId()) == null) throw ApiException.notFound("Customer not found");
        return read.vehicle(insertVehicle(b.customerId(), b, null));
    }

    @Transactional
    public Map<String, Object> updateVehicle(UUID id, Requests.Vehicle b) {
        Map<String, Object> c = Sql.cols();
        String reg = Check.text(b.reg(), "Registration no.", false, 20);
        putIf(c, "reg", reg == null ? null : reg.toUpperCase());
        putIf(c, "make", Check.text(b.make(), "Make"));
        putIf(c, "model", Check.text(b.model(), "Model"));
        putIf(c, "year", Check.integer(b.year(), "Year", 1950, 2030));
        putIf(c, "fuel", Check.oneOf(b.fuel(), "Fuel", ServiceCatalog.FUELS, false));
        putIf(c, "odo", Check.integer(b.odo(), "Odometer", 0, 5_000_000));
        if (read.vehicle(id) == null) throw ApiException.notFound("Vehicle not found");
        sql.patch("vehicles", id, c, false);
        return read.vehicle(id);
    }

    /* ---------- technicians ---------- */

    @Transactional
    public Map<String, Object> createTechnician(Requests.Technician b) {
        UUID id = sql.insert("INSERT INTO technicians (name, role, phone) VALUES (:n, :r, :p) RETURNING id",
                "n", Check.required(b.name(), "Name"),
                "r", b.role() == null || b.role().isBlank() ? "Mechanic" : Check.text(b.role(), "Role"),
                "p", orEmpty(Check.text(b.phone(), "Phone")));
        return read.technician(id);
    }

    @Transactional
    public Map<String, Object> updateTechnician(UUID id, Requests.Technician b) {
        Map<String, Object> c = Sql.cols();
        putIf(c, "name", Check.text(b.name(), "Name"));
        putIf(c, "role", Check.text(b.role(), "Role"));
        putIf(c, "phone", Check.text(b.phone(), "Phone"));
        if (read.technician(id) == null) throw ApiException.notFound("Technician not found");
        sql.patch("technicians", id, c, false);
        return read.technician(id);
    }

    @Transactional
    public Map<String, Object> toggleClock(UUID techId, CurrentUser user) {
        if (user.isTechnician() && !techId.equals(user.techId()))
            throw ApiException.forbidden("You can only clock yourself in or out");
        Boolean on = sql.value("SELECT clocked_in FROM technicians WHERE id = :id AND active FOR UPDATE", Boolean.class, "id", techId);
        if (on == null) throw ApiException.notFound("Technician not found");
        if (on) sql.update("UPDATE time_entries SET clock_out = now() WHERE technician_id = :id AND clock_out IS NULL", "id", techId);
        else sql.update("INSERT INTO time_entries (technician_id) VALUES (:id)", "id", techId);
        sql.update("UPDATE technicians SET clocked_in = NOT clocked_in WHERE id = :id", "id", techId);
        return read.technician(techId);
    }

    @Transactional
    public void deactivateTechnician(UUID id) {
        sql.update("UPDATE technicians SET active = false, clocked_in = false WHERE id = :id", "id", id);
    }

    static void putIf(Map<String, Object> m, String k, Object v) {
        if (v != null) m.put(k, v);
    }

    static String orEmpty(String s) {
        return s == null ? "" : s;
    }
}
