package lk.gunathilakamotors.garagedesk.web;

import java.util.Map;
import java.util.UUID;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import lk.gunathilakamotors.garagedesk.dto.Requests;
import lk.gunathilakamotors.garagedesk.service.PushService;

/**
 * Phones that receive push notifications. Staff use /api/devices, customers /api/customer/devices
 * (SecurityConfig lets each group reach only its own path). A token is always saved for the signed-in account.
 */
@RestController
@RequestMapping("/api")
@Tag(name = "Push notifications")
public class DeviceController {

    private final PushService push;

    public DeviceController(PushService push) {
        this.push = push;
    }

    @Operation(summary = "Register this phone's Firebase token for notifications. Answers whether push is on.")
    @PostMapping({"/devices", "/customer/devices"})
    public Map<String, Object> register(@Valid @RequestBody Requests.Device b, @AuthenticationPrincipal Jwt jwt) {
        push.register(UUID.fromString(jwt.getSubject()), b.token(), b.platform());
        return Map.of("ok", true, "push", push.enabled());
    }

    @Operation(summary = "Stop notifications to this phone (on sign-out)")
    @PostMapping({"/devices/remove", "/customer/devices/remove"})
    public Map<String, Object> remove(@Valid @RequestBody Requests.DeviceRemove b, @AuthenticationPrincipal Jwt jwt) {
        push.unregister(UUID.fromString(jwt.getSubject()), b.token());
        return Map.of("ok", true);
    }
}
