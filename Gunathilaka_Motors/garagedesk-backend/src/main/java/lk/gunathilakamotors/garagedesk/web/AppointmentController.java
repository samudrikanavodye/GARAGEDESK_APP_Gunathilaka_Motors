package lk.gunathilakamotors.garagedesk.web;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;
import lk.gunathilakamotors.garagedesk.service.BookingService;

/** Staff side of appointments, and the booking rules the owner manages. */
@RestController
@RequestMapping("/api")
@Tag(name = "Appointments")
public class AppointmentController {

    private static final String STAFF = "hasAnyRole('OWNER','ADVISOR')";

    private final AppointmentService appointments;
    private final BookingService booking;

    public AppointmentController(AppointmentService appointments, BookingService booking) {
        this.appointments = appointments;
        this.booking = booking;
    }

    @Operation(summary = "Appointments. status = open | action | Requested | Proposed | Confirmed | Arrived | Declined | Cancelled | NoShow")
    @GetMapping("/appointments")
    public List<Map<String, Object>> list(@RequestParam(required = false) String status,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
            @RequestParam(required = false) UUID customerId) {
        return appointments.search(status, from, to, customerId);
    }

    @GetMapping("/appointments/{id}")
    public Map<String, Object> get(@PathVariable UUID id) {
        return appointments.get(id);
    }

    @Operation(summary = "Book for a customer (phone call, walk-in); confirmed at once")
    @PostMapping("/appointments")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize(STAFF)
    public Map<String, Object> create(@Valid @RequestBody Requests.AppointmentCreate b, @AuthenticationPrincipal Jwt jwt) {
        return appointments.create(b, CurrentUser.from(jwt));
    }

    @PostMapping("/appointments/{id}/confirm")
    @PreAuthorize(STAFF)
    public Map<String, Object> confirm(@PathVariable UUID id, @RequestBody(required = false) Requests.AppointmentConfirm b,
            @AuthenticationPrincipal Jwt jwt) {
        return appointments.confirm(id, b, CurrentUser.from(jwt));
    }

    @Operation(summary = "Offer the customer another time")
    @PostMapping("/appointments/{id}/propose")
    @PreAuthorize(STAFF)
    public Map<String, Object> propose(@PathVariable UUID id, @Valid @RequestBody Requests.AppointmentPropose b,
            @AuthenticationPrincipal Jwt jwt) {
        return appointments.propose(id, b, CurrentUser.from(jwt));
    }

    @PostMapping("/appointments/{id}/decline")
    @PreAuthorize(STAFF)
    public Map<String, Object> decline(@PathVariable UUID id, @RequestBody(required = false) Requests.AppointmentNote b,
            @AuthenticationPrincipal Jwt jwt) {
        return appointments.decline(id, b, CurrentUser.from(jwt));
    }

    @PostMapping("/appointments/{id}/cancel")
    @PreAuthorize(STAFF)
    public Map<String, Object> cancel(@PathVariable UUID id, @RequestBody(required = false) Requests.AppointmentNote b,
            @AuthenticationPrincipal Jwt jwt) {
        return appointments.cancel(id, b, CurrentUser.from(jwt));
    }

    @PostMapping("/appointments/{id}/no-show")
    @PreAuthorize(STAFF)
    public Map<String, Object> noShow(@PathVariable UUID id, @AuthenticationPrincipal Jwt jwt) {
        return appointments.noShow(id, CurrentUser.from(jwt));
    }

    @Operation(summary = "The car has arrived: open a job card from the booking")
    @PostMapping("/appointments/{id}/arrived")
    @PreAuthorize(STAFF)
    public Map<String, Object> arrived(@PathVariable UUID id, @RequestBody(required = false) Requests.AppointmentArrived b,
            @AuthenticationPrincipal Jwt jwt) {
        return appointments.arrived(id, b, CurrentUser.from(jwt));
    }

    @Operation(summary = "Slots on a day with free bays (staff view: ignores notice and days-ahead rules)")
    @GetMapping("/availability")
    public Map<String, Object> availability(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @RequestParam(required = false) Integer minutes) {
        return booking.availability(date, minutes, false);
    }

    @GetMapping("/booking-settings")
    public Map<String, Object> settings() {
        Map<String, Object> s = booking.settings();
        s.put("waiting", appointments.waiting());
        return s;
    }

    @Operation(summary = "Opening hours, bays, slot length, notice, days ahead, booking on/off (owner)")
    @PutMapping("/booking-settings")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> updateSettings(@RequestBody Requests.BookingSettings b, @AuthenticationPrincipal Jwt jwt) {
        return booking.update(b, CurrentUser.from(jwt));
    }

    @PostMapping("/closed-dates")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> addClosed(@Valid @RequestBody Requests.ClosedDate b, @AuthenticationPrincipal Jwt jwt) {
        return booking.addClosedDate(b.date(), b.reason(), CurrentUser.from(jwt));
    }

    @DeleteMapping("/closed-dates/{date}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> removeClosed(@PathVariable @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @AuthenticationPrincipal Jwt jwt) {
        return booking.removeClosedDate(date, CurrentUser.from(jwt));
    }
}
