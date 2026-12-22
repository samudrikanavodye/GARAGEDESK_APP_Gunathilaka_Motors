package lk.gunathilakamotors.garagedesk.staffweb;

import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ModelAttribute;

import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;

/** Values every staff page needs: the signed-in person, the garage name and the waiting-requests badge. */
@ControllerAdvice(basePackages = "lk.gunathilakamotors.garagedesk.staffweb")
public class StaffModel {

    private final Sql sql;
    private final AppointmentService appointments;

    public StaffModel(Sql sql, AppointmentService appointments) {
        this.sql = sql;
        this.appointments = appointments;
    }

    public static StaffPrincipal current() {
        Authentication a = SecurityContextHolder.getContext().getAuthentication();
        return a != null && a.getPrincipal() instanceof StaffPrincipal p ? p : null;
    }

    @ModelAttribute("me")
    public StaffPrincipal me() {
        return current();
    }

    @ModelAttribute("garageName")
    public String garageName() {
        String n = sql.value("SELECT name FROM garage_settings WHERE id = 1", String.class);
        return n == null ? "GarageDesk" : n;
    }

    @ModelAttribute("waiting")
    public int waiting() {
        return current() == null ? 0 : appointments.waiting();
    }
}
