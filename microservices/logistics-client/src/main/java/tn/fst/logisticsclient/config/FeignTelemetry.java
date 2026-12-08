package tn.fst.logisticsclient.config;

import feign.micrometer.DefaultFeignObservationConvention;
import feign.micrometer.MicrometerObservationCapability;
import io.micrometer.observation.ObservationRegistry;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class FeignTelemetry {
 @Bean MicrometerObservationCapability feignObservationCapability(ObservationRegistry registry){
  // Feign and Boot RestClient have different label conventions; retain both under distinct metric names.
  return new MicrometerObservationCapability(registry,new DefaultFeignObservationConvention(){
   @Override public String getName(){return "feign.client.requests";}
  });
 }
}
