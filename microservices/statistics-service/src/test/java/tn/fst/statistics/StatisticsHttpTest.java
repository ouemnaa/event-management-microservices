package tn.fst.statistics;
import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.util.*;
import org.junit.jupiter.api.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import static org.assertj.core.api.Assertions.assertThat;
@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false","dependencies.resilience.permits=1000","dependencies.resilience.retry-delay=1ms"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class StatisticsHttpTest {
 static HttpServer stub;static volatile String unavailable="";
 static String participants="[{\"idPart\": 7, \"nom\": \"Demo\", \"prenom\": \"Emna\", \"tache\": \"INVITE\", \"active\": true}]";
 static String logistics="[{\"idLog\": 8, \"description\": \"Chairs\", \"reserve\": true, \"prixUnit\": 2.5, \"quantite\": 4, \"archived\": false}]";
 static String feedback="[{\"eventId\": 1, \"totalFeedbacks\": 2, \"averageRating\": 4.0}]";
 static String snapshots="[{\"event\": {\"idEvent\": 1, \"description\": \"Conference\", \"dateDebut\": \"2020-01-01\", \"dateFin\": \"2020-01-02\", \"cout\": 99}, \"participantIds\": [7], \"logisticsIds\": [8]}]";
 static {try{stub=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);
  for(String prefix:List.of("/api/v1/events","/api/v1/participants","/logistics","/api/v1/feedback"))stub.createContext(prefix,e->{String path=e.getRequestURI().getPath();String body=path.contains("events")?snapshots:path.contains("participants")?participants:path.contains("feedback")?feedback:logistics;byte[] bytes=body.getBytes();e.getResponseHeaders().add("Content-Type","application/json");e.sendResponseHeaders(!unavailable.isEmpty()&&path.contains(unavailable)?503:200,bytes.length);e.getResponseBody().write(bytes);e.close();});stub.start();
 }catch(Exception e){throw new ExceptionInInitializerError(e);}}
 @DynamicPropertySource static void urls(DynamicPropertyRegistry p){for(String name:List.of("events-service","participant-service","logistics-service","feedback-service"))p.add("spring.cloud.openfeign.client.config."+name+".url",()->"http://127.0.0.1:"+stub.getAddress().getPort());}
 @AfterAll static void stop(){stub.stop(0);}
 @BeforeEach void reset(){unavailable="";}
 @LocalServerPort int port;
 HttpResponse<String> get(String path)throws Exception{return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/api/v1/event-stats"+path)).build(),HttpResponse.BodyHandlers.ofString());}
 @Test void combinesRealHttpResponsesWithOriginalFieldNames()throws Exception{
  var response=get("/1");assertThat(response.statusCode()).isEqualTo(200);var json=new tools.jackson.databind.ObjectMapper().readTree(response.body());
  assertThat(json.get("nbParticipants").asInt()).isEqualTo(1);assertThat(json.get("participantsParTache").get("INVITE").asInt()).isEqualTo(1);
  assertThat(json.get("nbLogistics").asInt()).isEqualTo(1);assertThat(json.get("coutLogistiqueReservee").asDouble()).isEqualTo(10);
  assertThat(json.get("nbFeedbacks").asInt()).isEqualTo(2);assertThat(json.get("averageRating").asDouble()).isEqualTo(4);assertThat(json.get("dureeJours").asInt()).isEqualTo(2);
 }
 @Test void globalTotalsAndFilters()throws Exception{
  var summary=get("/summary");assertThat(summary.statusCode()).isEqualTo(200);var json=new tools.jackson.databind.ObjectMapper().readTree(summary.body());
  assertThat(json.get("nbEvents").asInt()).isEqualTo(1);assertThat(json.get("nbParticipants").asInt()).isEqualTo(1);assertThat(json.get("tauxReservation").asDouble()).isEqualTo(100);assertThat(json.get("coutTotalLogistiqueReservee").asDouble()).isEqualTo(10);
  assertThat(get("/between/2020-01-01/2020-01-01").body()).contains("Conference");assertThat(get("/upcoming").body()).isEqualTo("[]");assertThat(get("/between/2020-02-01/2020-01-01").statusCode()).isEqualTo(400);assertThat(get("/99").statusCode()).isEqualTo(404);
 }
 @Test void missingDependencyIsErrorNeverZero()throws Exception{
  for(String name:List.of("participants","logistics","feedback")){unavailable=name;var response=get("/1");assertThat(response.statusCode()).isEqualTo(503);assertThat(response.body()).doesNotContain("coutLogistiqueReservee","averageRating");}unavailable="";assertThat(get("/1").statusCode()).isEqualTo(200);
 }
}
