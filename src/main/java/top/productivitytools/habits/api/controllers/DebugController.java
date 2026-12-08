package top.productivitytools.habits.api.controllers;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.Map;

import lombok.RequiredArgsConstructor;
import org.springframework.core.env.Environment;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/debug")
@RequiredArgsConstructor
public class DebugController {

    private final Environment environment;

    @GetMapping("/debug")
    public String Hello() {
        return "Hello World12";
    }

    /**
     * Returns the OS hostname of the machine serving this request.
     * Used to tell which home server (primary/secondary) is behind habit-api.productivitytools.top,
     * and as a safety guard by the backup/restore scripts.
     */
    @GetMapping("/servername")
    public Map<String, String> serverName() {
        return Map.of("serverName", resolveHostName());
    }

    /** Where the runtime configuration comes from (Home.Configuration sync) – no secrets. */
    @GetMapping("/config")
    public Map<String, String> config() {
        String dir = System.getenv().getOrDefault("HOME_CONFIGURATION_DIR",
                System.getProperty("user.home") + "/github/Home.Configuration");
        java.io.File file = new java.io.File(dir, "ProductivityTools.Habits.Api.properties");
        return Map.of(
                "serverName", resolveHostName(),
                "configFile", file.getPath(),
                "configFileExists", String.valueOf(file.isFile()),
                "serverPort", String.valueOf(environment.getProperty("server.port", "8080")),
                "datasourceUrl", String.valueOf(environment.getProperty("spring.datasource.url", "")));
    }

    private static String resolveHostName() {
        String fromEnv = System.getenv("HOSTNAME");
        if (fromEnv != null && !fromEnv.isBlank()) {
            return fromEnv;
        }
        try {
            return InetAddress.getLocalHost().getHostName();
        } catch (UnknownHostException e) {
            return "unknown";
        }
    }
}
