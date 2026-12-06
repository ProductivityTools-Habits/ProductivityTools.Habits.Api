package top.productivitytools.habits.api.controllers;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/debug")
public class DebugController {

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
