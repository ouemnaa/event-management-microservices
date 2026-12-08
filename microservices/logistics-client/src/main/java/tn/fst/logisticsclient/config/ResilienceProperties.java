package tn.fst.logisticsclient.config;
import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

@ConfigurationProperties("logistics.resilience")
public record ResilienceProperties(
    @DefaultValue("3") int maxAttempts,
    @DefaultValue("500ms") Duration retryDelay,
    @DefaultValue("5") int permits,
    @DefaultValue("1s") Duration refreshPeriod,
    @DefaultValue("0s") Duration permitTimeout,
    @DefaultValue("10") int windowSize,
    @DefaultValue("5") int minimumCalls,
    @DefaultValue("50") float failureThreshold,
    @DefaultValue("10s") Duration openDuration,
    @DefaultValue("3") int halfOpenCalls) { }
