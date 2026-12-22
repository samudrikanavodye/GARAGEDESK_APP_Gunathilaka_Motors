package lk.gunathilakamotors.garagedesk.web;

import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.security.access.prepost.PreAuthorize;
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
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.AccountService;
import lk.gunathilakamotors.garagedesk.service.AuditService;
import lk.gunathilakamotors.garagedesk.service.AuthService;

/** Sign-in, first-run set-up, passwords and staff accounts. */
@RestController
@RequestMapping("/api")
@Tag(name = "Accounts")
public class AuthController {

    private final AuthService auth;
    private final AccountService accounts;
    private final AuditService audit;

    public AuthController(AuthService auth, AccountService accounts, AuditService audit) {
        this.auth = auth;
        this.accounts = accounts;
        this.audit = audit;
    }

    @Operation(summary = "Sign in and receive a bearer token (locked for 15 minutes after 5 wrong passwords)")
    @PostMapping("/auth/login")
    public Map<String, Object> login(@Valid @RequestBody Requests.Login body) {
        return auth.login(body.email(), body.password());
    }

    @Operation(summary = "The signed-in user")
    @GetMapping("/auth/me")
    public Map<String, Object> me(@AuthenticationPrincipal Jwt jwt) {
        return auth.me(CurrentUser.from(jwt).id());
    }

    @Operation(summary = "Change your own password; returns a new token (other devices are signed out)")
    @PostMapping("/auth/password")
    public Map<String, Object> changePassword(@Valid @RequestBody Requests.PasswordChange b, @AuthenticationPrincipal Jwt jwt) {
        return accounts.changeOwnPassword(CurrentUser.from(jwt), b);
    }

    @Operation(summary = "First-run set-up: garage profile and owner account. Only works on an empty server.")
    @PostMapping("/setup")
    @ResponseStatus(HttpStatus.CREATED)
    public Map<String, Object> setup(@Valid @RequestBody Requests.Setup b) {
        return accounts.setup(b);
    }

    @Operation(summary = "Staff accounts (owner)")
    @GetMapping("/users")
    @PreAuthorize("hasRole('OWNER')")
    public List<Map<String, Object>> users() {
        return accounts.list();
    }

    @Operation(summary = "Create a staff account (owner). A technician account also gets a technician profile.")
    @PostMapping("/users")
    @ResponseStatus(HttpStatus.CREATED)
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> createUser(@Valid @RequestBody Requests.UserCreate b, @AuthenticationPrincipal Jwt jwt) {
        return Map.of("user", accounts.create(b, CurrentUser.from(jwt)));
    }

    @Operation(summary = "Change name, email, role or disable an account (owner)")
    @PatchMapping("/users/{id}")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> updateUser(@PathVariable UUID id, @RequestBody Requests.UserUpdate b, @AuthenticationPrincipal Jwt jwt) {
        return Map.of("user", accounts.update(id, b, CurrentUser.from(jwt)));
    }

    @Operation(summary = "Recent security events: sign-ins, account changes, voids, deletes (owner)")
    @GetMapping("/audit")
    @PreAuthorize("hasRole('OWNER')")
    public List<Map<String, Object>> auditLog(@RequestParam(defaultValue = "200") int limit) {
        return audit.recent(limit);
    }

    @Operation(summary = "Set a new password for a staff member or customer account (owner); signs them out everywhere")
    @PostMapping("/users/{id}/password")
    @PreAuthorize("hasRole('OWNER')")
    public Map<String, Object> resetPassword(@PathVariable UUID id, @Valid @RequestBody Requests.PasswordReset b,
            @AuthenticationPrincipal Jwt jwt) {
        return Map.of("user", accounts.resetPassword(id, b.password(), CurrentUser.from(jwt)));
    }
}
