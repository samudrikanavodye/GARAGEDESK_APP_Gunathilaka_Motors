package lk.gunathilakamotors.garagedesk.staffweb;

import java.io.IOException;
import java.util.Map;

import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.filter.OncePerRequestFilter;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import jakarta.servlet.http.HttpSession;
import lk.gunathilakamotors.garagedesk.common.Client;
import lk.gunathilakamotors.garagedesk.common.Sql;
import lk.gunathilakamotors.garagedesk.config.AppProperties;

/**
 * For every staff web request: the account must still be active with the same role and password version
 * (disabling a user or resetting a password ends their web sessions too), and remote access must be allowed.
 * With remote-staff = none, the staff pages do not exist for internet visitors at all.
 */
public class StaffSessionFilter extends OncePerRequestFilter {

    private final Sql sql;
    private final AppProperties props;

    public StaffSessionFilter(Sql sql, AppProperties props) {
        this.sql = sql;
        this.props = props;
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        boolean remote = Client.isRemote(request);
        if (remote && "none".equals(props.remoteStaff())) {
            response.sendError(404);
            return;
        }
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth != null && auth.getPrincipal() instanceof StaffPrincipal p) {
            Map<String, Object> u = sql.one("SELECT role, token_version FROM users WHERE id = :id AND active", "id", p.id());
            boolean ok = u != null && p.role().equals(u.get("role"))
                    && ((Number) u.get("token_version")).intValue() == p.version()
                    && (!remote || props.staffMayWorkRemotely(p.role()));
            if (!ok) {
                SecurityContextHolder.clearContext();
                HttpSession s = request.getSession(false);
                if (s != null) s.invalidate();
                // htmx requests need a header to do a full-page redirect
                response.setHeader("HX-Redirect", "/staff/login?expired");
                response.sendRedirect("/staff/login?expired");
                return;
            }
        }
        chain.doFilter(request, response);
    }
}
