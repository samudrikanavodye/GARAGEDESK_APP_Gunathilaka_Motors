package lk.gunathilakamotors.garagedesk.service;

import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Client;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;

/** Sign-in and tokens for staff and customers. */
@Service
public class AuthService {

    public static final Set<String> STAFF_ROLES = Set.of("owner", "advisor", "technician");
    public static final Set<String> CUSTOMER_ROLES = Set.of("customer");

    /** Passwords that are refused outright because they are guessed first. */
    private static final Set<String> COMMON = Set.of("password1", "password123", "passw0rd", "12345678a", "abc12345",
            "qwerty123", "1qaz2wsx", "letmein1", "welcome1", "admin123", "iloveyou1", "sunshine1", "monkey123",
            "a1234567", "1234567a", "123456789a", "aa123456", "abcd1234", "test1234", "garage123");

    private final Sql sql;
    private final PasswordEncoder passwords;
    private final JwtEncoder encoder;
    private final AppProperties props;
    private final LoginGuard guard;
    private final AuditService audit;

    public AuthService(Sql sql, PasswordEncoder passwords, JwtEncoder encoder, AppProperties props, LoginGuard guard,
            AuditService audit) {
        this.sql = sql;
        this.passwords = passwords;
        this.encoder = encoder;
        this.props = props;
        this.guard = guard;
        this.audit = audit;
    }

    /** Staff sign-in for the mobile app (owner) and the API. */
    @Transactional
    public Map<String, Object> login(String email, String password) {
        UUID id = verify(email, password, STAFF_ROLES, "This is a customer account. Sign in from the customer screen.");
        String role = sql.value("SELECT role FROM users WHERE id = :id", String.class, "id", id);
        if (Client.isRemote() && !props.staffMayWorkRemotely(role)) {
            audit.log(id, email, "login.refused-remote", role);
            throw ApiException.forbidden("Staff sign-in from outside the garage network is turned off. Use the garage Wi-Fi.");
        }
        return issue(id);
    }

    /** Customer sign-in for the mobile app. */
    @Transactional
    public Map<String, Object> customerLogin(String email, String password) {
        UUID id = verify(email, password, CUSTOMER_ROLES, "This is a garage staff account. Use \"Garage staff sign-in\".");
        return issue(id);
    }

    /**
     * Checks email + password and the role group; returns the user id.
     * Wrong email and wrong password give the same message, so accounts cannot be discovered.
     */
    public UUID verify(String email, String password, Set<String> roles, String wrongGroupMessage) {
        String ip = Client.ip();
        guard.checkNotLocked(email, ip);
        Map<String, Object> u = sql.one("""
                SELECT id, password_hash, role, name FROM users WHERE lower(email) = lower(:email) AND active""",
                "email", email == null ? "" : email.trim());
        if (u == null || password == null || !passwords.matches(password, (String) u.get("password_hash"))) {
            boolean locked = guard.failed(email, ip);
            if (u != null && STAFF_ROLES.contains(u.get("role"))) {
                audit.log((UUID) u.get("id"), email, locked ? "login.locked" : "login.failed", "");
            }
            throw ApiException.unauthorized("Email or password is incorrect");
        }
        UUID id = (UUID) u.get("id");
        String role = (String) u.get("role");
        if (!roles.contains(role)) throw ApiException.forbidden(wrongGroupMessage);
        guard.succeeded(email);
        sql.update("UPDATE users SET last_login_at = now() WHERE id = :id", "id", id);
        if (STAFF_ROLES.contains(role)) audit.log(id, (String) u.get("name"), "login", role);
        return id;
    }

    /** A signed token plus the user, for a user that exists and is active. */
    public Map<String, Object> issue(UUID userId) {
        Map<String, Object> u = sql.one("""
                SELECT id, name, email, role, technician_id, customer_id, token_version FROM users WHERE id = :id AND active""",
                "id", userId);
        if (u == null) throw ApiException.unauthorized("Account no longer active");
        String role = (String) u.get("role");
        Object techId = u.get("technician_id");
        Instant now = Instant.now();
        Instant expires = now.plus(Duration.ofHours(props.tokenHours()));
        JwtClaimsSet.Builder claims = JwtClaimsSet.builder()
                .issuer("garagedesk")
                .subject(userId.toString())
                .issuedAt(now)
                .expiresAt(expires)
                .claim("name", u.get("name"))
                .claim("role", role)
                .claim("roles", List.of(role.toUpperCase(Locale.ROOT)))
                .claim("ver", ((Number) u.get("token_version")).intValue());
        if (techId != null) claims.claim("techId", techId.toString());
        String token = encoder.encode(JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(), claims.build()))
                .getTokenValue();

        Map<String, Object> user = new LinkedHashMap<>();
        user.put("id", userId);
        user.put("name", u.get("name"));
        user.put("email", u.get("email"));
        user.put("role", role);
        user.put("techId", techId);
        user.put("customerId", u.get("customer_id"));
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("token", token);
        out.put("expiresAt", expires.toString());
        out.put("user", user);
        return out;
    }

    public Map<String, Object> me(UUID userId) {
        Map<String, Object> u = sql.one("""
                SELECT id, name, email, role, technician_id AS "techId", customer_id AS "customerId"
                  FROM users WHERE id = :id AND active""", "id", userId);
        if (u == null) throw ApiException.unauthorized("Account no longer active");
        return u;
    }

    /** Password rules for every account. */
    public static String checkPassword(String password) {
        if (password == null || password.length() < 8)
            throw ApiException.badRequest("Password must be at least 8 characters");
        if (password.length() > 100) throw ApiException.badRequest("Password is too long");
        if (!password.matches(".*[A-Za-z].*") || !password.matches(".*\\d.*"))
            throw ApiException.badRequest("Password must contain letters and numbers");
        if (COMMON.contains(password.toLowerCase(Locale.ROOT)))
            throw ApiException.badRequest("This password is too common. Choose another one.");
        return password;
    }
}
