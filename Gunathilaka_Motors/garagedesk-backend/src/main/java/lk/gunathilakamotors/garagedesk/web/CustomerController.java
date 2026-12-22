package lk.gunathilakamotors.garagedesk.web;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.AppointmentService;
import lk.gunathilakamotors.garagedesk.service.AuthService;
import lk.gunathilakamotors.garagedesk.service.BookingService;
import lk.gunathilakamotors.garagedesk.service.CustomerPortalService;
import lk.gunathilakamotors.garagedesk.service.PasswordResetService;

/**
 * The customer side of the mobile app. Reachable from the internet. Only customer accounts may use it
 * (SecurityConfig), and every call works on the signed-in customer's own records only.
 */
@RestController
@RequestMapping("/api/customer")
@Tag(name = "Customer app")
public class CustomerController {

    private final CustomerPortalService portal;
    private final AuthService auth;
    private final PasswordResetService resets;
    private final AppointmentService appointments;
    private final BookingService booking;

    public CustomerController(CustomerPortalService portal, AuthService auth, PasswordResetService resets,
            AppointmentService appointments, BookingService booking) {
        this.portal = portal;
        this.auth = auth;
        this.resets = resets;
        this.appointments = appointments;
        this.booking = booking;
    }

    private static UUID user(Jwt jwt) {
        return UUID.fromString(jwt.getSubject());
    }

    /* ---------- public ---------- */

    @Operation(summary = "Garage details, opening hours and booking rules (no sign-in)")
    @GetMapping("/garage")
    public Map<String, Object> garage() {
        return portal.garage();
    }

    @Operation(summary = "Create a customer account; returns a token")
    @PostMapping("/register")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> register(@Valid @RequestBody Requests.CustomerRegister b) {
        return portal.register(b);
    }

    @Operation(summary = "Customer sign-in")
    @PostMapping("/login")
    public Map<String, Object> login(@Valid @RequestBody Requests.Login b) {
        return auth.customerLogin(b.email(), b.password());
    }

    @Operation(summary = "Email a password reset code (same answer whether or not the email has an account)")
    @PostMapping("/password/forgot")
    public Map<String, Object> forgot(@Valid @RequestBody Requests.ForgotPassword b) {
        return resets.request(b.email());
    }

    @Operation(summary = "Set a new password with the emailed code; returns a token")
    @PostMapping("/password/reset")
    public Map<String, Object> reset(@Valid @RequestBody Requests.ResetPassword b) {
        return resets.reset(b.email(), b.code(), b.password());
    }

    /* ---------- signed-in customer ---------- */

    @GetMapping("/me")
    public Map<String, Object> me(@AuthenticationPrincipal Jwt jwt) {
        return portal.me(user(jwt));
    }

    @PatchMapping("/me")
    public Map<String, Object> updateMe(@RequestBody Requests.CustomerProfile b, @AuthenticationPrincipal Jwt jwt) {
        return portal.updateProfile(user(jwt), b);
    }

    @Operation(summary = "Change password; returns a new token (other phones are signed out)")
    @PostMapping("/me/password")
    public Map<String, Object> password(@Valid @RequestBody Requests.PasswordChange b, @AuthenticationPrincipal Jwt jwt) {
        return portal.changePassword(user(jwt), b);
    }

    @Operation(summary = "Delete the customer's account (password required); open bookings are cancelled")
    @PostMapping("/me/delete")
    public Map<String, Object> delete(@Valid @RequestBody Requests.DeleteAccount b, @AuthenticationPrincipal Jwt jwt) {
        return portal.deleteAccount(user(jwt), b.password());
    }

    @GetMapping("/vehicles")
    public List<Map<String, Object>> vehicles(@AuthenticationPrincipal Jwt jwt) {
        return portal.vehicles(user(jwt));
    }

    @PostMapping("/vehicles")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> addVehicle(@RequestBody Requests.CustomerVehicle b, @AuthenticationPrincipal Jwt jwt) {
        return portal.addVehicle(user(jwt), b);
    }

    @PatchMapping("/vehicles/{id}")
    public Map<String, Object> updateVehicle(@PathVariable UUID id, @RequestBody Requests.CustomerVehicle b,
            @AuthenticationPrincipal Jwt jwt) {
        return portal.updateVehicle(user(jwt), id, b);
    }

    @Operation(summary = "Free times on a day")
    @GetMapping("/availability")
    public Map<String, Object> availability(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date) {
        return booking.availability(date, null, true);
    }

    @GetMapping("/appointments")
    public List<Map<String, Object>> appointments(@AuthenticationPrincipal Jwt jwt) {
        return appointments.search(null, null, null, portal.customerOf(user(jwt)));
    }

    @Operation(summary = "Ask for a service, inspection or repair at a free time; the garage confirms it")
    @PostMapping("/appointments")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> request(@Valid @RequestBody Requests.AppointmentRequest b, @AuthenticationPrincipal Jwt jwt) {
        UUID u = user(jwt);
        return appointments.request(portal.customerOf(u), u, b);
    }

    @PostMapping("/appointments/{id}/cancel")
    public Map<String, Object> cancel(@PathVariable UUID id, @AuthenticationPrincipal Jwt jwt) {
        return appointments.customerCancel(portal.customerOf(user(jwt)), id);
    }

    @Operation(summary = "Accept the new time the garage offered")
    @PostMapping("/appointments/{id}/accept")
    public Map<String, Object> accept(@PathVariable UUID id, @AuthenticationPrincipal Jwt jwt) {
        return appointments.customerAccept(portal.customerOf(user(jwt)), id);
    }

    @GetMapping("/jobs")
    public List<Map<String, Object>> jobs(@AuthenticationPrincipal Jwt jwt) {
        return portal.jobs(user(jwt));
    }

    @GetMapping("/invoices")
    public List<Map<String, Object>> invoices(@AuthenticationPrincipal Jwt jwt) {
        return portal.invoices(user(jwt));
    }
}
