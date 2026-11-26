package stirling.software.common.service;

import java.util.Collections;
import java.util.Map;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Service;

import jakarta.annotation.PreDestroy;

import lombok.extern.slf4j.Slf4j;

import stirling.software.common.model.ApplicationProperties;

/**
 * Offline build: telemetry sink.
 *
 * <p>The upstream implementation shipped every captured event to PostHog over HTTPS. This build
 * must not open any network connection, so the whole PostHog client (queue manager, HTTP sender,
 * API key and host) has been removed: the class is kept as a no-op sink purely so that the
 * PDF-processing call sites stay untouched (minimal diff against upstream).
 *
 * <p>Do not reintroduce a network client here when rebasing onto a newer upstream release; see
 * OFFLINE_BUILD.md.
 */
@Service
@Slf4j
public class PostHogService {

    private final String appVersion;

    public PostHogService(
            @Qualifier("UUID") String uuid,
            @Qualifier("configDirMounted") boolean configDirMounted,
            @Qualifier("appVersion") String appVersion,
            ApplicationProperties applicationProperties,
            @Autowired(required = false) UserServiceInterface userService,
            Environment env) {
        this.appVersion = appVersion;
        log.debug("Telemetry disabled: offline build never sends analytics events");
    }

    /** No-op. Retained for API compatibility with the upstream call sites. */
    public void captureEvent(String eventName, Map<String, Object> properties) {
        // intentionally does nothing - no network, no disk writes
    }

    /** No-op: returns an empty snapshot instead of collecting and shipping host metrics. */
    public Map<String, Object> captureServerMetrics() {
        return Collections.emptyMap();
    }

    /** No-op: returns an empty snapshot instead of shipping application properties. */
    public Map<String, Object> captureApplicationProperties() {
        return Collections.emptyMap();
    }

    @PreDestroy
    public void shutdown() {
        // nothing to flush or close
    }

    /** Kept for callers that only need the locally known version string. */
    public String getAppVersion() {
        return appVersion;
    }
}
