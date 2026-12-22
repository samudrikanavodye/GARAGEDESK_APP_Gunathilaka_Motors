package lk.gunathilakamotors.garagedesk.staffweb;

import java.io.Serializable;
import java.util.UUID;

import lk.gunathilakamotors.garagedesk.common.CurrentUser;

/** The staff member signed in to the web app, kept in the session. version = users.token_version at sign-in. */
public record StaffPrincipal(UUID id, String name, String email, String role, UUID techId, int version) implements Serializable {

    public CurrentUser user() {
        return new CurrentUser(id, name, role, techId);
    }

    public boolean isOwner() {
        return "owner".equals(role);
    }

    public boolean isOffice() {
        return "owner".equals(role) || "advisor".equals(role);
    }

    public boolean isTechnician() {
        return "technician".equals(role);
    }

    public String roleLabel() {
        return switch (role) {
            case "owner" -> "Owner";
            case "advisor" -> "Service advisor";
            default -> "Technician";
        };
    }
}
