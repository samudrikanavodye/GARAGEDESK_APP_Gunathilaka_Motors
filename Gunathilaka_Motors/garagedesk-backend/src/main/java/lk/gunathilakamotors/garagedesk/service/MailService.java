package lk.gunathilakamotors.garagedesk.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Service;

import lk.gunathilakamotors.garagedesk.config.AppProperties;

/**
 * Sends plain-text emails when an SMTP server is set in config\application.yml (spring.mail.*).
 * Without one, emails are skipped (and logged), and customers who forget their password ask the garage.
 */
@Service
public class MailService {

    private static final Logger log = LoggerFactory.getLogger(MailService.class);

    private final ObjectProvider<JavaMailSender> sender;
    private final AppProperties props;

    public MailService(ObjectProvider<JavaMailSender> sender, AppProperties props) {
        this.sender = sender;
        this.props = props;
    }

    public boolean enabled() {
        return sender.getIfAvailable() != null && !props.mailFrom().isBlank();
    }

    @Async
    public void send(String to, String subject, String text) {
        JavaMailSender s = sender.getIfAvailable();
        if (s == null || props.mailFrom().isBlank() || to == null || to.isBlank()) {
            log.info("Email not sent (email is not set up): {}", subject);
            return;
        }
        try {
            SimpleMailMessage m = new SimpleMailMessage();
            m.setFrom(props.mailFrom());
            m.setTo(to);
            m.setSubject(subject);
            m.setText(text);
            s.send(m);
        } catch (RuntimeException e) {
            log.warn("Could not send email '{}'", subject, e);
        }
    }
}
