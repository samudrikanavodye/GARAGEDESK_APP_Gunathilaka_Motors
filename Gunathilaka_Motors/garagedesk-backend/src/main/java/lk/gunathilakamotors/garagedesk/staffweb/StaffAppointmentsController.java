package lk.gunathilakamotors.garagedesk.staffweb;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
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
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;
import lk.gunathilakamotors.garagedesk.service.BookingService;

/** Booking requests, the appointment diary, and turning an arrival into a job card. */
@Controller
@RequestMapping("/staff/appointments")
public class StaffAppointmentsController {

    private static final String OFFICE = "hasAnyRole('OWNER','ADVISOR')";

    private final AppointmentService appointments;
    private final BookingService booking;
    private final ReadModel read;

    public StaffAppointmentsController(AppointmentService appointments, BookingService booking, ReadModel read) {
        this.appointments = appointments;
        this.booking = booking;
        this.read = read;
    }

    @GetMapping
    public String list(@RequestParam(defaultValue = "action") String tab,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date, Model model) {
        LocalDate today = booking.today();
        LocalDate day = date == null ? today : date;
        List<Map<String, Object>> rows = switch (tab) {
            case "day" -> appointments.search(null, day, day, null);
            case "upcoming" -> appointments.search("open", today, today.plusDays(60), null);
            case "past" -> appointments.search(null, today.minusDays(60), today.minusDays(1), null);
            default -> appointments.search("action", null, null, null);
        };
        model.addAttribute("nav", "appointments");
        model.addAttribute("tab", tab);
        model.addAttribute("day", day.toString());
        model.addAttribute("prevDay", day.minusDays(1).toString());
        model.addAttribute("nextDay", day.plusDays(1).toString());
        model.addAttribute("rows", rows);
        if ("day".equals(tab)) model.addAttribute("availability", booking.availability(day, null, false));
        return "staff/appointments";
    }

    @GetMapping("/{id}")
    public String show(@PathVariable UUID id, Model model) {
        Map<String, Object> a = appointments.get(id);
        model.addAttribute("nav", "appointments");
        model.addAttribute("a", a);
        model.addAttribute("techs", read.technicians());
        model.addAttribute("availability", booking.availability(LocalDate.parse((String) a.get("date")), null, false));
        return "staff/appointment";
    }

    @PostMapping("/{id}/confirm")
    @PreAuthorize(OFFICE)
    public String confirm(@PathVariable UUID id, @RequestParam(required = false) Integer minutes,
            @RequestParam(required = false) String note, RedirectAttributes flash) {
        appointments.confirm(id, new Requests.AppointmentConfirm(minutes, note), StaffModel.current().user());
        flash.addFlashAttribute("ok", "Booking confirmed.");
        return "redirect:/staff/appointments/" + id;
    }

    @PostMapping("/{id}/propose")
    @PreAuthorize(OFFICE)
    public String propose(@PathVariable UUID id, @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam String start, @RequestParam(required = false) Integer minutes,
            @RequestParam(required = false) String note, RedirectAttributes flash) {
        appointments.propose(id, new Requests.AppointmentPropose(date, start, minutes, note), StaffModel.current().user());
        flash.addFlashAttribute("ok", "New time sent to the customer.");
        return "redirect:/staff/appointments/" + id;
    }

    @PostMapping("/{id}/decline")
    @PreAuthorize(OFFICE)
    public String decline(@PathVariable UUID id, @RequestParam(required = false) String note, RedirectAttributes flash) {
        appointments.decline(id, new Requests.AppointmentNote(note), StaffModel.current().user());
        flash.addFlashAttribute("ok", "Request declined.");
        return "redirect:/staff/appointments/" + id;
    }

    @PostMapping("/{id}/cancel")
    @PreAuthorize(OFFICE)
    public String cancel(@PathVariable UUID id, @RequestParam(required = false) String note, RedirectAttributes flash) {
        appointments.cancel(id, new Requests.AppointmentNote(note), StaffModel.current().user());
        flash.addFlashAttribute("ok", "Booking cancelled.");
        return "redirect:/staff/appointments/" + id;
    }

    @PostMapping("/{id}/no-show")
    @PreAuthorize(OFFICE)
    public String noShow(@PathVariable UUID id, RedirectAttributes flash) {
        appointments.noShow(id, StaffModel.current().user());
        flash.addFlashAttribute("ok", "Marked as no-show.");
        return "redirect:/staff/appointments/" + id;
    }

    @PostMapping("/{id}/arrived")
    @PreAuthorize(OFFICE)
    public String arrived(@PathVariable UUID id, @RequestParam(required = false) String techId,
            @RequestParam(required = false) Integer odoIn, RedirectAttributes flash) {
        Map<String, Object> out = appointments.arrived(id,
                new Requests.AppointmentArrived(techId == null || techId.isBlank() ? null : UUID.fromString(techId), odoIn),
                StaffModel.current().user());
        @SuppressWarnings("unchecked")
        Map<String, Object> job = (Map<String, Object>) out.get("job");
        flash.addFlashAttribute("ok", "Job card JC-" + job.get("no") + " opened.");
        return "redirect:/staff/jobs/" + job.get("id");
    }

    @GetMapping("/new")
    @PreAuthorize(OFFICE)
    public String form(@RequestParam UUID customerId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date, Model model) {
        Map<String, Object> c = read.customer(customerId);
        if (c == null) throw ApiException.notFound("Customer not found");
        LocalDate day = date == null ? booking.today() : date;
        model.addAttribute("nav", "appointments");
        model.addAttribute("customer", c);
        model.addAttribute("vehicles", read.vehiclesOf(customerId));
        model.addAttribute("kinds", ServiceCatalog.APPOINTMENT_KINDS);
        model.addAttribute("types", ServiceCatalog.types());
        model.addAttribute("day", day.toString());
        model.addAttribute("availability", booking.availability(day, null, false));
        model.addAttribute("slotMinutes", booking.settings().get("slotMinutes"));
        return "staff/appointment-new";
    }

    @PostMapping
    @PreAuthorize(OFFICE)
    public String create(@RequestParam UUID customerId, @RequestParam UUID vehicleId, @RequestParam String kind,
            @RequestParam(required = false) String serviceType,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date, @RequestParam String start,
            @RequestParam(required = false) Integer minutes, @RequestParam(required = false) String note, RedirectAttributes flash) {
        Map<String, Object> a = appointments.create(new Requests.AppointmentCreate(null, customerId, vehicleId, kind, serviceType,
                date, start, minutes, note), StaffModel.current().user());
        flash.addFlashAttribute("ok", "Booking APT-" + a.get("no") + " saved.");
        return "redirect:/staff/appointments/" + a.get("id");
    }
}
