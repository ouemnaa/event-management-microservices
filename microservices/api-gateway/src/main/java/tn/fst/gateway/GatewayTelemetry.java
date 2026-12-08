package tn.fst.gateway;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.cloud.gateway.filter.headers.observation.*;

@Configuration
public class GatewayTelemetry {
 @Bean GatewayObservationConvention gatewayObservationConvention(){
  // Gateway's route labels differ from Boot RestClient labels. Distinct names prevent
  // Prometheus rejecting the same metric name with incompatible label keys.
  return new DefaultGatewayObservationConvention(){
   @Override public String getName(){return "gateway.downstream.requests";}
  };
 }
}
