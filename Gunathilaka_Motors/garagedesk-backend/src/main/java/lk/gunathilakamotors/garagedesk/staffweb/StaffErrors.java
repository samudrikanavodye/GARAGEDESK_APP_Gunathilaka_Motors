package lk.gunathilakamotors.garagedesk.staffweb;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.authorization.AuthorizationDeniedException;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.servlet.support.RequestContextUtils;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import lk.gunathilakamotors.garagedesk.common.ApiException;

/**
 * Errors in the staff web app. A refused change (stock too low, invoice locked...) goes back to the page
 * it came from with the message shown at the top; a page that cannot be shown gets the error page.
 */
@ControllerAdvice(basePackages = "lk.gunathilakamotors.garagedesk.staffweb")
public class StaffErrors {

    private static final Logger log = LoggerFactory.getLogger(StaffErrors.class);

    @ExceptionHandler(ApiException.class)
    public String api(ApiException e, HttpServletRequest request, HttpServletResponse response, Model model) {
        return handle(e.getMessage(), e.getStatus().value(), request, response, model);
    }

    @ExceptionHandler({AccessDeniedException.class, AuthorizationDeniedException.class})
    public String denied(RuntimeException e, HttpServletRequest request, HttpServletResponse response, Model model) {
        return handle("Your role cannot do this", 403, request, response, model);
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public String badValue(MethodArgumentTypeMismatchException e, HttpServletRequest request, HttpServletResponse response,
            Model model) {
        return handle(e.getName() + " is not valid", 400, request, response, model);
    }

    @ExceptionHandler(Exception.class)
    public String other(Exception e, HttpServletRequest request, HttpServletResponse response, Model model) {
        log.error("Staff web error", e);
        return handle("Something went wrong. The error was written to the server log.", 500, request, response, model);
    }

    private String handle(String message, int status, HttpServletRequest request, HttpServletResponse response, Model model) {
        if ("POST".equals(request.getMethod())) {
            String back = request.getHeader("Referer");
            String path = safePath(back);
            if (path != null) {
                RequestContextUtils.getOutputFlashMap(request).put("error", message);
                return "redirect:" + path;
            }
        }
        response.setStatus(status);
        model.addAttribute("status", status);
        model.addAttribute("message", message);
        model.addAttribute("me", StaffModel.current());
        return "staff/error";
    }

    /** Only redirect back to our own staff pages (never to another site named in a forged Referer). */
    static String safePath(String referer) {
        if (referer == null) return null;
        try {
            java.net.URI u = java.net.URI.create(referer);
            String p = u.getRawPath();
            if (p == null || !p.startsWith("/staff") || p.contains("//") || p.contains("\\")) return null;
            String q = u.getRawQuery();
            return q == null ? p : p + "?" + q;
        } catch (IllegalArgumentException e) {
            return null;
        }
    }
}
