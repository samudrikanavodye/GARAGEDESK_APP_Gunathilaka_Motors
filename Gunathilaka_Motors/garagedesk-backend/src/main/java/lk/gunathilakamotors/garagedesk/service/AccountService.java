package lk.gunathilakamotors.garagedesk.service;

import java.math.BigDecimal;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Client;
import lk.gunathilakamotors.garagedesk.common.Check;
import lk.gunathilakamotors.garagedesk.common.CurrentUser;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.dto.Requests;

/** First-run set-up, staff accounts and passwords. */
@Service
public class AccountService {

    public static final List<String> ROLES = List.of("owner", "advisor", "technician");
    private static final String USER_COLS = """
            u.id, u.name, u.email, u.role, u.active, u.technician_id AS "techId",
            u.last_login_at AS "lastLoginAt", u.created_at AS "createdAt\"""";

    private final Sql sql;
    private final PasswordEncoder passwords;
    private final AuthService auth;
    private final AuditService audit;

    public AccountService(Sql sql, PasswordEncoder passwords, AuthService auth, AuditService audit) {
        this.sql = sql;
        this.passwords = passwords;
        this.auth = auth;
        this.audit = audit;
    }

    public boolean setupRequired() {
        Integer n = sql.value("SELECT count(*)::int FROM users", Integer.class);
        return n == null || n == 0;
    }

    /** Creates the garage profile and the owner account. Works once: only while there are no users. */
    @Transactional
    public Map<String, Object> setup(Requests.Setup b) {
        // A server reachable from the internet must not be claimable by a stranger: set-up only on the garage network.
        if (Client.isRemote()) throw ApiException.forbidden("Set up the garage from the garage network (Wi-Fi), not over the internet.");
        // Serialise concurrent set-up attempts, then check again inside the lock.
        sql.update("LOCK TABLE users IN EXCLUSIVE MODE");
        if (!setupRequired()) throw ApiException.conflict("This server is already set up. Sign in instead.");
        Requests.GarageSetup g = b.garage();
        sql.update("""
                INSERT INTO garage_settings (id, name, tagline, address, phone, email, reg, tax_rate, labour_rate)
                VALUES (1, :name, :tagline, :address, :phone, :email, :reg, :tax, :rate)
                ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, tagline = EXCLUDED.tagline, address = EXCLUDED.address,
                  phone = EXCLUDED.phone, email = EXCLUDED.email, reg = EXCLUDED.reg, tax_rate = EXCLUDED.tax_rate,
                  labour_rate = EXCLUDED.labour_rate, updated_at = now()""",
                "name", Check.text(g.name(), "Garage name", true, 120),
                "tagline", orEmpty(Check.text(g.tagline(), "Tagline")),
                "address", orEmpty(Check.text(g.address(), "Address")),
                "phone", orEmpty(Check.text(g.phone(), "Phone")),
                "email", orEmpty(Check.text(g.email(), "Email")),
                "reg", orEmpty(Check.text(g.reg(), "Business registration")),
                "tax", g.taxRate() == null ? BigDecimal.ZERO : g.taxRate(),
                "rate", g.labourRate() == null ? BigDecimal.ZERO : g.labourRate());
        UUID id = insertUser(b.ownerName(), b.email(), "owner", b.password(), null);
        audit.log(id, b.ownerName(), "setup", "garage and owner account created");
        return auth.issue(id);
    }

    public List<Map<String, Object>> list() {
        return sql.list("SELECT " + USER_COLS + " FROM users u WHERE u.role <> 'customer' ORDER BY u.active DESC, u.role, u.name");
    }

    @Transactional
    public Map<String, Object> create(Requests.UserCreate b, CurrentUser me) {
        String role = Check.oneOf(b.role(), "Role", ROLES, true);
        UUID techId = b.techId();
        if ("technician".equals(role)) {
            if (techId == null) {
                techId = sql.insert("INSERT INTO technicians (name, role, phone) VALUES (:n, :r, :p) RETURNING id",
                        "n", Check.required(b.name(), "Name"),
                        "r", b.techRole() == null || b.techRole().isBlank() ? "Mechanic" : Check.text(b.techRole(), "Job title"),
                        "p", orEmpty(Check.text(b.phone(), "Phone")));
            } else if (sql.value("SELECT true FROM technicians WHERE id = :id AND active", Boolean.class, "id", techId) == null) {
                throw ApiException.notFound("Technician not found");
            }
        } else {
            techId = null;
        }
        UUID id = insertUser(b.name(), b.email(), role, b.password(), techId);
        audit.log(me.id(), me.name(), "user.create", b.email() + " as " + role);
        return one(id);
    }

    @Transactional
    public Map<String, Object> update(UUID id, Requests.UserUpdate b, CurrentUser me) {
        Map<String, Object> u = sql.one("SELECT role, active FROM users WHERE id = :id FOR UPDATE", "id", id);
        if (u == null || "customer".equals(u.get("role"))) throw ApiException.notFound("User not found");
        String role = b.role() == null ? (String) u.get("role") : Check.oneOf(b.role(), "Role", ROLES, true);
        boolean active = b.active() == null ? (Boolean) u.get("active") : b.active();
        boolean wasActiveOwner = "owner".equals(u.get("role")) && (Boolean) u.get("active");
        if (wasActiveOwner && (!"owner".equals(role) || !active) && activeOwners() <= 1)
            throw ApiException.conflict("Keep at least one active owner account");
        if (id.equals(me.id()) && !active) throw ApiException.conflict("You cannot disable your own account");

        Map<String, Object> c = Sql.cols();
        String name = Check.text(b.name(), "Name");
        if (name != null && !name.isEmpty()) c.put("name", name);
        if (b.email() != null) c.put("email", email(b.email()));
        c.put("role", role);
        c.put("active", active);
        sql.patch("users", id, c, false);
        // Role or access changed: old sign-ins must stop working.
        if (!role.equals(u.get("role")) || active != (Boolean) u.get("active")) bumpTokenVersion(id);
        audit.log(me.id(), me.name(), "user.update", id + " role=" + role + " active=" + active);
        return one(id);
    }

    @Transactional
    public Map<String, Object> resetPassword(UUID id, String password, CurrentUser me) {
        if (sql.value("SELECT true FROM users WHERE id = :id", Boolean.class, "id", id) == null)
            throw ApiException.notFound("User not found");
        sql.update("UPDATE users SET password_hash = :h WHERE id = :id",
                "h", passwords.encode(AuthService.checkPassword(password)), "id", id);
        bumpTokenVersion(id);
        audit.log(me.id(), me.name(), "user.password-reset", String.valueOf(id));
        return one(id);
    }

    /** The signed-in user changes their own password; returns a fresh token for this phone. */
    @Transactional
    public Map<String, Object> changeOwnPassword(CurrentUser me, Requests.PasswordChange b) {
        String hash = sql.value("SELECT password_hash FROM users WHERE id = :id AND active", String.class, "id", me.id());
        if (hash == null) throw ApiException.unauthorized("Account no longer active");
        if (!passwords.matches(b.current(), hash)) throw ApiException.badRequest("Current password is incorrect");
        sql.update("UPDATE users SET password_hash = :h WHERE id = :id",
                "h", passwords.encode(AuthService.checkPassword(b.password())), "id", me.id());
        bumpTokenVersion(me.id());
        return auth.issue(me.id());
    }

    private UUID insertUser(String name, String email, String role, String password, UUID techId) {
        String mail = email(email);
        if (sql.value("SELECT true FROM users WHERE lower(email) = lower(:e)", Boolean.class, "e", mail) != null)
            throw ApiException.conflict("A user with this email already exists");
        return sql.insert("""
                INSERT INTO users (email, name, role, password_hash, technician_id)
                VALUES (:e, :n, :r, :h, CAST(:t AS uuid)) RETURNING id""",
                "e", mail, "n", Check.text(name, "Name", true, 120), "r", role,
                "h", passwords.encode(AuthService.checkPassword(password)), "t", techId);
    }

    private Map<String, Object> one(UUID id) {
        return sql.one("SELECT " + USER_COLS + " FROM users u WHERE u.id = :id", "id", id);
    }

    private int activeOwners() {
        Integer n = sql.value("SELECT count(*)::int FROM users WHERE role = 'owner' AND active", Integer.class);
        return n == null ? 0 : n;
    }

    private void bumpTokenVersion(UUID id) {
        sql.update("UPDATE users SET token_version = token_version + 1 WHERE id = :id", "id", id);
    }

    private static String email(String e) {
        String s = Check.text(e, "Email", true, 200).toLowerCase(Locale.ROOT);
        if (!s.matches("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")) throw ApiException.badRequest("Email address is not valid");
        return s;
    }

    private static String orEmpty(String s) {
        return s == null ? "" : s;
    }
}
