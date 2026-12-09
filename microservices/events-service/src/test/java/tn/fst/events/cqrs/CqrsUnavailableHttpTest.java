package tn.fst.events.cqrs;

import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.ActiveProfiles;
import static org.assertj.core.api.Assertions.assertThat;

/** Boots the real Axon wiring against a deliberately unavailable endpoint, with durable H2 tokens. */
@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false","spring.datasource.url=jdbc:h2:mem:cqrs-offline;DB_CLOSE_DELAY=-1","spring.jpa.hibernate.ddl-auto=create-drop","axon.axonserver.servers=127.0.0.1:1"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("cqrs")
class CqrsUnavailableHttpTest {
 @LocalServerPort int port;
 HttpResponse<String> call(String method,String path,String body)throws Exception{return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/api/v1/events/cqrs"+path)).header("Content-Type","application/json").method(method,HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());}
 @Test void offlineCommandsFailExplicitlyWithoutCrudFallback()throws Exception{var r=call("POST","/commands","{\"description\":\"Offline\",\"dateDebut\":\"2020-01-01\",\"dateFin\":\"2020-01-02\",\"cout\":10}");assertThat(r.statusCode()).isEqualTo(503);assertThat(r.body()).contains("Axon Server unavailable");}
 @Test void persistentQuerySideDoesNotRequireAxonConnection()throws Exception{assertThat(call("GET","/queries","").body()).isEqualTo("[]");assertThat(call("GET","/queries/999","").statusCode()).isEqualTo(404);assertThat(call("GET","/status","").body()).contains("\"axonConnected\":false");}
 @Test void invalidCommandsStillReturnValidationError()throws Exception{assertThat(call("POST","/commands","{\"description\":\"Bad dates\",\"dateDebut\":\"2020-02-01\",\"dateFin\":\"2020-01-02\",\"cout\":10}").statusCode()).isEqualTo(400);}
 @Test void openApiDescribesActualContracts()throws Exception{
  var response=HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/v3/api-docs")).build(),HttpResponse.BodyHandlers.ofString());
  assertThat(response.statusCode()).isEqualTo(200);assertThat(response.body()).contains("/api/v1/events/cqrs/commands","/api/v1/events/{id}/participants/{participantId}","/api/v1/events/{id}/logistics/{resource}","202","EventWriteRequest","EventCreatedEvent","EventUpdatedEvent");
 }
}
