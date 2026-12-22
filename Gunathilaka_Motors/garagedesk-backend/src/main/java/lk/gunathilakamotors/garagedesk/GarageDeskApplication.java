package lk.gunathilakamotors.garagedesk;

import java.util.TimeZone;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;
import org.springframework.scheduling.annotation.EnableScheduling;

@SpringBootApplication
@ConfigurationPropertiesScan
@EnableScheduling
@org.springframework.scheduling.annotation.EnableAsync
public class GarageDeskApplication {

    public static void main(String[] args) {
        // The JDBC driver uses the JVM time zone for the DB session, so "today" matches the workshop.
        String tz = System.getenv().getOrDefault("APP_TIMEZONE", "Asia/Colombo");
        TimeZone.setDefault(TimeZone.getTimeZone(tz));
        SpringApplication.run(GarageDeskApplication.class, args);
    }
}
