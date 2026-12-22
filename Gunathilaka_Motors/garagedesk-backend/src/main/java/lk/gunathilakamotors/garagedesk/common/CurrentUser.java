package lk.gunathilakamotors.garagedesk.common;

import java.util.UUID;

import org.springframework.security.oauth2.jwt.Jwt;

/** The signed-in user, read from the login token. */
public record CurrentUser(UUID id, String name, String role, UUID techId) {

    public static CurrentUser from(Jwt jwt) {
        String tech = jwt.getClaimAsString("techId");
        return new CurrentUser(
                UUID.fromString(jwt.getSubject()),
                jwt.getClaimAsString("name"),
                jwt.getClaimAsString("role"),
                tech == null || tech.isBlank() ? null : UUID.fromString(tech));
    }

    public boolean isTechnician() {
        return "technician".equals(role);
    }

    public boolean isOwner() {
        return "owner".equals(role);
    }
}
