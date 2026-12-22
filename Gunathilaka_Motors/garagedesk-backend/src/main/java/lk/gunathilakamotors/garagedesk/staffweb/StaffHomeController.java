package lk.gunathilakamotors.garagedesk.staffweb;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.web.WebAttributes;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.read.ReadModel;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;
import lk.gunathilakamotors.garagedesk.service.AuditService;
import lk.gunathilakamotors.garagedesk.service.BookingService;
import lk.gunathilakamotors.garagedesk.service.StockService;

/** Sign-in page, dashboard and the owner's security log. */
@Controller
public class StaffHomeController {

    private final ReadModel read;
    private final Sql sql;
    private final Lookup lookup;
    private final AppointmentService appointments;
    private final BookingService booking;
    private final StockService stock;
    private final AuditService audit;

    public StaffHomeController(ReadModel read, Sql sql, Lookup lookup, AppointmentService appointments, BookingService booking,
            StockService stock, AuditService audit) {
        this.read = read;
        this.sql = sql;
        this.lookup = lookup;
        this.appointments = appointments;
        this.booking = booking;
        this.stock = stock;
        this.audit = audit;
    }

    @GetMapping("/")
    public String root() {
        return "redirect:/staff";
    }

    @GetMapping("/staff/login")
    public String login(HttpServletRequest request, Model model, @RequestParam(required = false) String error) {
        if (StaffModel.current() != null) return "redirect:/staff";
        HttpSession s = request.getSession(false);
        if (error != null && s != null && s.getAttribute(WebAttributes.AUTHENTICATION_EXCEPTION) instanceof Exception e) {
            model.addAttribute("loginError", e.getMessage());
            s.removeAttribute(WebAttributes.AUTHENTICATION_EXCEPTION);
        } else if (error != null) {
            model.addAttribute("loginError", "Email or password is incorrect");
        }
        return "staff/login";
    }

    @GetMapping("/staff")
    public String dashboard(Model model) {
        StaffPrincipal me = StaffModel.current();
        LocalDate today = booking.today();
        List<Map<String, Object>> open = lookup.jobs(read.jobs("j.status <> 'Delivered'", new MapSqlParameterSource()));
        model.addAttribute("nav", "dashboard");
        model.addAttribute("openJobs", open);
        model.addAttribute("todayJobs", open.stream().filter(j -> today.toString().equals(j.get("date"))).toList());
        model.addAttribute("readyJobs", open.stream().filter(j -> "Ready".equals(j.get("status"))).toList());
        model.addAttribute("myJobs", me != null && me.techId() != null
                ? open.stream().filter(j -> me.techId().equals(j.get("techId"))).toList() : List.of());
        model.addAttribute("requests", appointments.search("action", null, null, null));
        model.addAttribute("todayAppointments", appointments.search("open", today, today, null));
        model.addAttribute("lowStock", stock.lowStock());
        if (me != null && me.isOffice()) {
            model.addAttribute("unpaid", sql.one("""
                    SELECT count(*)::int AS n, COALESCE(sum(total), 0) AS total FROM invoice_totals WHERE status = 'Unpaid'"""));
        }
        model.addAttribute("bookingOn", booking.settings().get("enabled"));
        return "staff/dashboard";
    }

    @GetMapping("/staff/audit")
    @PreAuthorize("hasRole('OWNER')")
    public String auditLog(Model model) {
        model.addAttribute("nav", "audit");
        model.addAttribute("events", audit.recent(300));
        return "staff/audit";
    }
}
