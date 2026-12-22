package lk.gunathilakamotors.garagedesk.web;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.tags.Tag;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.PeopleService;

/** Customers, vehicles and technicians. */
@RestController
@RequestMapping("/api")
@Tag(name = "Customers, vehicles & technicians")
public class PeopleController {

    private static final String STAFF = "hasAnyRole('OWNER','ADVISOR')";

    private final PeopleService people;
    private final ReadModel read;
    private final Sql sql;

    public PeopleController(PeopleService people, ReadModel read, Sql sql) {
        this.people = people;
        this.read = read;
        this.sql = sql;
    }

    /* ---------- customers ---------- */

    @GetMapping("/customers")
    public List<Map<String, Object>> customers(@RequestParam(required = false) String q) {
        if (q == null || q.isBlank()) return read.customers();
        return sql.list("""
                SELECT DISTINCT c.id, c.name, c.phone, c.email, c.address, c.created_at AS "createdAt"
                  FROM customers c LEFT JOIN vehicles v ON v.customer_id = c.id
                 WHERE c.name ILIKE :q OR c.phone ILIKE :q OR v.reg ILIKE :q
                 ORDER BY c.name""", "q", "%" + q.trim() + "%");
    }

    @GetMapping("/customers/{id}")
    public Map<String, Object> customer(@PathVariable UUID id) {
        Map<String, Object> c = read.customer(id);
        if (c == null) throw ApiException.notFound("Customer not found");
        Map<String, Object> out = new LinkedHashMap<>(c);
        out.put("vehicles", read.vehiclesOf(id));
        out.put("jobs", read.jobs("j.customer_id = :c", new MapSqlParameterSource("c", id)));
        return out;
    }

    @PostMapping("/customers")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> createCustomer(@RequestBody Requests.Customer b) {
        return Map.of("customer", people.createCustomer(b));
    }

    @PatchMapping("/customers/{id}")
    @PreAuthorize(STAFF)
    public Map<String, Object> updateCustomer(@PathVariable UUID id, @RequestBody Requests.Customer b) {
        return Map.of("customer", people.updateCustomer(id, b));
    }

    @DeleteMapping("/customers/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> deleteCustomer(@PathVariable UUID id) {
        people.deleteCustomer(id);
        return Map.of("deleted", id);
    }

    @io.swagger.v3.oas.annotations.Operation(summary = "Move a customer's vehicles, jobs, bookings and app account into another customer, then delete it")
    @PostMapping("/customers/{id}/merge-into/{targetId}")
    @PreAuthorize(STAFF)
    public Map<String, Object> merge(@PathVariable UUID id, @PathVariable UUID targetId) {
        return Map.of("customer", people.mergeCustomer(id, targetId));
    }

    /* ---------- vehicles ---------- */

    @GetMapping("/vehicles")
    public List<Map<String, Object>> vehicles(@RequestParam(required = false) UUID customerId) {
        return customerId == null ? read.vehicles() : read.vehiclesOf(customerId);
    }

    @PostMapping("/vehicles")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> createVehicle(@RequestBody Requests.Vehicle b) {
        return Map.of("vehicle", people.createVehicle(b));
    }

    @PatchMapping("/vehicles/{id}")
    @PreAuthorize(STAFF)
    public Map<String, Object> updateVehicle(@PathVariable UUID id, @RequestBody Requests.Vehicle b) {
        return Map.of("vehicle", people.updateVehicle(id, b));
    }

    /* ---------- technicians ---------- */

    @GetMapping("/technicians")
    public List<Map<String, Object>> technicians() {
        return read.technicians();
    }

    @PostMapping("/technicians")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> createTechnician(@RequestBody Requests.Technician b) {
        return Map.of("tech", people.createTechnician(b));
    }

    @PatchMapping("/technicians/{id}")
    @PreAuthorize(STAFF)
    public Map<String, Object> updateTechnician(@PathVariable UUID id, @RequestBody Requests.Technician b) {
        return Map.of("tech", people.updateTechnician(id, b));
    }

    @PostMapping("/technicians/{id}/clock")
    public Map<String, Object> clock(@PathVariable UUID id, @AuthenticationPrincipal Jwt jwt) {
        return Map.of("tech", people.toggleClock(id, CurrentUser.from(jwt)));
    }

    @GetMapping("/technicians/{id}/time")
    public List<Map<String, Object>> timeEntries(@PathVariable UUID id) {
        return sql.list("""
                SELECT clock_in AS "in", clock_out AS "out",
                       round(extract(epoch FROM (COALESCE(clock_out, now()) - clock_in)) / 3600, 2)::float AS hours
                  FROM time_entries WHERE technician_id = :id ORDER BY clock_in DESC LIMIT 50""", "id", id);
    }

    @DeleteMapping("/technicians/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> deleteTechnician(@PathVariable UUID id) {
        people.deactivateTechnician(id);
        return Map.of("deleted", id);
    }
}
