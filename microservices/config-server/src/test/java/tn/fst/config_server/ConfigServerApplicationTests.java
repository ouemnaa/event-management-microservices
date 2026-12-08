package tn.fst.config_server;
import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import static org.assertj.core.api.Assertions.assertThat;
@SpringBootTest(properties="spring.cloud.config.server.native.search-locations=file:../config-repo/",webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class ConfigServerApplicationTests {
 @LocalServerPort int port;
 @Test void servesAllConsumerConfigurations() throws Exception {
  for(String service:new String[]{"api-gateway","logistics-service","logistics-client","events-service","participant-service","feedback-service","statistics-service"}) {
   var r=HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/"+service+"/default")).build(),HttpResponse.BodyHandlers.ofString());
   assertThat(r.statusCode()).isEqualTo(200); assertThat(r.body()).contains(service+".yml","eureka.client.service-url.defaultZone");
  }
 }
}
