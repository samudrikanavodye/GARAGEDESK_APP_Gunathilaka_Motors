package lk.gunathilakamotors.garagedesk.staffweb;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import lk.gunathilakamotors.garagedesk.catalog.ServiceCatalog;
import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;
import lk.gunathilakamotors.garagedesk.service.AuditService;
import lk.gunathilakamotors.garagedesk.service.PeopleService;

/** Customers and their vehicles, and merging an app sign-up into an existing customer record. */
@Controller
@RequestMapping("/staff/customers")
public class StaffCustomersController {

    private static final String OFFICE = "hasAnyRole('OWNER','ADVISOR')";

    private final PeopleService people;
    private final ReadModel read;
    private final Sql sql;
    private final Lookup lookup;
    private final AppointmentService appointments;
    private final AuditService audit;

    public StaffCustomersController(PeopleService people, ReadModel read, Sql sql, Lookup lookup, AppointmentService appointments,
            AuditService audit) {
        this.people = people;
        this.read = read;
        this.sql = sql;
        this.lookup = lookup;
        this.appointments = appointments;
        this.audit = audit;
    }

    @GetMapping
    public String list(@RequestParam(required = false) String q, Model model) {
        String term = q == null ? "" : q.trim();
        List<Map<String, Object>> rows = sql.list("""
                SELECT c.id, c.name, c.phone, c.email,
                       (SELECT string_agg(v.reg, ', ' ORDER BY v.reg) FROM vehicles v WHERE v.customer_id = c.id) AS regs,
                       EXISTS (SELECT 1 FROM users u WHERE u.customer_id = c.id) AS "hasApp"
                  FROM customers c
                 WHERE :q = '' OR c.name ILIKE :like OR c.phone ILIKE :like OR c.email ILIKE :like
                    OR EXISTS (SELECT 1 FROM vehicles v WHERE v.customer_id = c.id AND v.reg ILIKE :like)
                 ORDER BY c.name LIMIT 200""", "q", term, "like", "%" + term + "%");
        model.addAttribute("nav", "customers");
        model.addAttribute("rows", rows);
        model.addAttribute("q", term);
        return "staff/customers";
    }

    @GetMapping("/new")
    @PreAuthorize(OFFICE)
    public String form(Model model) {
        model.addAttribute("nav", "customers");
        model.addAttribute("fuels", ServiceCatalog.FUELS);
        return "staff/customer-new";
    }

    @PostMapping
    @PreAuthorize(OFFICE)
    public String create(@RequestParam String name, @RequestParam String phone, @RequestParam(required = false) String email,
            @RequestParam(required = false) String address, @RequestParam(required = false) String reg,
            @RequestParam(required = false) String make, @RequestParam(required = false) String model,
            @RequestParam(required = false) Integer year, @RequestParam(required = false) String fuel, RedirectAttributes flash) {
        Map<String, Object> c = people.createCustomer(new Requests.Customer(null, name, phone, email, address));
        UUID id = Lookup.uuid(c.get("id"));
        if (reg != null && !reg.isBlank())
            people.createVehicle(new Requests.Vehicle(null, id, reg, make, model, year, fuel, null));
        flash.addFlashAttribute("ok", "Customer saved.");
        return "redirect:/staff/customers/" + id;
    }

    @GetMapping("/{id}")
    public String show(@PathVariable UUID id, Model model) {
        Map<String, Object> c = read.customer(id);
        if (c == null) throw ApiException.notFound("Customer not found");
        model.addAttribute("nav", "customers");
        model.addAttribute("c", c);
        model.addAttribute("vehicles", read.vehiclesOf(id));
        model.addAttribute("jobs", lookup.jobs(read.jobs("j.customer_id = :c", new MapSqlParameterSource("c", id))));
        model.addAttribute("appointments", appointments.search(null, null, null, id));
        model.addAttribute("account", sql.one("""
                SELECT email, created_at AS "createdAt", last_login_at AS "lastLoginAt" FROM users WHERE customer_id = :c""", "c", id));
        // Likely duplicates: same phone or email, for merging an app sign-up into the existing record
        model.addAttribute("matches", sql.list("""
                SELECT id, name, phone, email FROM customers
                 WHERE id <> :c AND ((phone <> '' AND regexp_replace(phone, '[^0-9]', '', 'g') = regexp_replace(:phone, '[^0-9]', '', 'g'))
                                     OR (email <> '' AND lower(email) = lower(:email)))
                 ORDER BY name LIMIT 10""", "c", id, "phone", String.valueOf(c.get("phone")), "email", String.valueOf(c.get("email"))));
        model.addAttribute("fuels", ServiceCatalog.FUELS);
        return "staff/customer";
    }

    @PostMapping("/{id}")
    @PreAuthorize(OFFICE)
    public String update(@PathVariable UUID id, @RequestParam String name, @RequestParam String phone,
            @RequestParam(required = false) String email, @RequestParam(required = false) String address, RedirectAttributes flash) {
        people.updateCustomer(id, new Requests.Customer(null, name, phone, email == null ? "" : email, address == null ? "" : address));
        flash.addFlashAttribute("ok", "Customer updated.");
        return "redirect:/staff/customers/" + id;
    }

    @PostMapping("/{id}/vehicles")
    @PreAuthorize(OFFICE)
    public String addVehicle(@PathVariable UUID id, @RequestParam String reg, @RequestParam(required = false) String make,
            @RequestParam(required = false) String model, @RequestParam(required = false) Integer year,
            @RequestParam(required = false) String fuel, @RequestParam(required = false) Integer odo, RedirectAttributes flash) {
        people.createVehicle(new Requests.Vehicle(null, id, reg, make, model, year, fuel, odo));
        flash.addFlashAttribute("ok", "Vehicle added.");
        return "redirect:/staff/customers/" + id;
    }

    @PostMapping("/{id}/merge")
    @PreAuthorize(OFFICE)
    public String merge(@PathVariable UUID id, @RequestParam UUID into, RedirectAttributes flash) {
        people.mergeCustomer(id, into);
        StaffPrincipal me = StaffModel.current();
        audit.log(me.id(), me.name(), "customer.merge", id + " -> " + into);
        flash.addFlashAttribute("ok", "Customers merged. Vehicles, jobs, bookings and the app account are on this record now.");
        return "redirect:/staff/customers/" + into;
    }
}
