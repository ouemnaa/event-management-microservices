package tn.fst.events.cqrs;

import io.micrometer.core.instrument.*;
import io.micrometer.core.instrument.binder.MeterBinder;
import org.axonframework.axonserver.connector.AxonServerConnectionManager;
import org.axonframework.config.Configuration;
import org.axonframework.eventhandling.TrackingEventProcessor;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;

/** Bounded operational gauges; no aggregate, event or trace identifiers are metric tags. */
@Component @Profile("cqrs")
public class CqrsMetrics implements MeterBinder {
 private final Configuration axon;private final AxonServerConnectionManager connections;
 public CqrsMetrics(Configuration axon,AxonServerConnectionManager connections){this.axon=axon;this.connections=connections;}
 @Override public void bindTo(MeterRegistry registry){
  Gauge.builder("events.axon.connected",connections,c->c.isConnected(c.getDefaultContext())?1:0).description("Axon connection available").register(registry);
  Gauge.builder("events.projection.running",axon,c->processor(c).isRunning()?1:0).register(registry);
  Gauge.builder("events.projection.error",axon,c->processor(c).isError()?1:0).register(registry);
 }
 private TrackingEventProcessor processor(Configuration c){return c.eventProcessingConfiguration().eventProcessor("event-read-model",TrackingEventProcessor.class).orElseThrow();}
}
