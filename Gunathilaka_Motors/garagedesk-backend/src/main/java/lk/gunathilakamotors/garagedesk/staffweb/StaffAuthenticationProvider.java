package lk.gunathilakamotors.garagedesk.staffweb;

import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

import org.springframework.security.authentication.AuthenticationProvider;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.LockedException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.stereotype.Component;

import lk.gunathilakamotors.garagedesk.common.ApiException;
import lk.gunathilakamotors.garagedesk.common.Client;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;
import lk.gunathilakamotors.garagedesk.service.AuthService;

/** Staff web sign-in: same password checks, lockout and audit as the API, and the same remote-access rule. */
@Component
public class StaffAuthenticationProvider implements AuthenticationProvider {

    private final AuthService auth;
    private final Sql sql;
    private final AppProperties props;

    public StaffAuthenticationProvider(AuthService auth, Sql sql, AppProperties props) {
        this.auth = auth;
        this.sql = sql;
        this.props = props;
    }

    @Override
    public Authentication authenticate(Authentication a) throws AuthenticationException {
        String email = a.getName();
        String password = a.getCredentials() == null ? "" : a.getCredentials().toString();
        UUID id;
        try {
            id = auth.verify(email, password, AuthService.STAFF_ROLES, "Customer accounts use the mobile app.");
        } catch (ApiException e) {
            if (e.getStatus().value() == 429) throw new LockedException(e.getMessage());
            throw new BadCredentialsException(e.getMessage());
        }
        Map<String, Object> u = sql.one("""
                SELECT id, name, email, role, technician_id, token_version FROM users WHERE id = :id AND active""", "id", id);
        if (u == null) throw new BadCredentialsException("Email or password is incorrect");
        String role = (String) u.get("role");
        if (Client.isRemote() && !props.staffMayWorkRemotely(role))
            throw new BadCredentialsException("Sign in from the garage network (Wi-Fi). Access from outside is turned off for your role.");
        StaffPrincipal p = new StaffPrincipal(id, (String) u.get("name"), (String) u.get("email"), role,
                (UUID) u.get("technician_id"), ((Number) u.get("token_version")).intValue());
        return new UsernamePasswordAuthenticationToken(p, null,
                List.of(new SimpleGrantedAuthority("ROLE_" + role.toUpperCase(Locale.ROOT))));
    }

    @Override
    public boolean supports(Class<?> type) {
        return UsernamePasswordAuthenticationToken.class.isAssignableFrom(type);
    }
}
