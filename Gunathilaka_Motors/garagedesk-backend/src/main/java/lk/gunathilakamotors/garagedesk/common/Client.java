package lk.gunathilakamotors.garagedesk.common;

import org.springframework.web.context.request.RequestContextHolder;
import org.springframework.web.context.request.ServletRequestAttributes;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Where the current request comes from.
 *
 * Requests from the internet arrive through Cloudflare Tunnel: the cloudflared program on this PC
 * forwards them over HTTPS-terminated plain HTTP from 127.0.0.1 with a Cf-Connecting-Ip header.
 * Tomcat is set to trust forwarding headers ONLY from 127.0.0.1 (application.yml), so a device on the
 * garage network cannot pretend to be someone else. Garage-network requests are plain HTTP.
 */
public final class Client {

    private Client() {
    }

    public static HttpServletRequest current() {
        if (RequestContextHolder.getRequestAttributes() instanceof ServletRequestAttributes a) return a.getRequest();
        return null;
    }

    /** True when the request came in from the internet (through the tunnel). */
    public static boolean isRemote(HttpServletRequest r) {
        if (r == null) return false;
        return r.isSecure() || r.getHeader("Cf-Connecting-Ip") != null;
    }

    public static boolean isRemote() {
        return isRemote(current());
    }

    /** Client IP: the real visitor address for tunnel requests, the device address on the garage network. */
    public static String ip(HttpServletRequest r) {
        if (r == null) return "";
        String ip = r.getRemoteAddr();
        return ip == null ? "" : ip;
    }

    public static String ip() {
        return ip(current());
    }
}
