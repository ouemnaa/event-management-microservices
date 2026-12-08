package tn.fst.feedback;
import com.sun.net.httpserver.HttpServer;
import java.net.*;
import java.net.http.*;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import tn.fst.feedback.persistence.FeedbackRepository;
import static org.assertj.core.api.Assertions.*;
@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false","spring.datasource.url=jdbc:h2:mem:feedback;DB_CLOSE_DELAY=-1","spring.jpa.hibernate.ddl-auto=create-drop","dependencies.resilience.permits=1000","dependencies.resilience.retry-delay=1ms"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class FeedbackHttpTest {
 static HttpServer stub;static volatile boolean registered=true;static volatile LocalDate end=LocalDate.now().minusDays(1);static volatile int eventStatus=200;static volatile int participantStatus=200;
 static {
  try{stub=HttpServer.create(new InetSocketAddress("127.0.0.1",0),0);stub.setExecutor(Executors.newCachedThreadPool(r->{var t=new Thread(r);t.setDaemon(true);return t;}));
   stub.createContext("/api/v1/events",e->{var event=Map.of("idEvent",1,"description","Test","dateDebut","2020-01-01","dateFin",end.toString());String body=e.getRequestURI().getPath().contains("eligibility")?json(Map.of("event",event,"registered",registered)):json(event);send(e,eventStatus,body);});
   stub.createContext("/api/v1/participants",e->send(e,participantStatus,json(Map.of("idPart",7,"nom","Demo","prenom","Emna","tache","INVITE","active",true))));stub.start();
  }catch(Exception e){throw new ExceptionInInitializerError(e);}
 }
 static void send(com.sun.net.httpserver.HttpExchange e,int status,String body)throws java.io.IOException{byte[] bytes=body.getBytes();e.getResponseHeaders().add("Content-Type","application/json");e.sendResponseHeaders(status,bytes.length);e.getResponseBody().write(bytes);e.close();}
 @DynamicPropertySource static void urls(DynamicPropertyRegistry p){for(String name:List.of("events-service","participant-service"))p.add("spring.cloud.openfeign.client.config."+name+".url",()->"http://127.0.0.1:"+stub.getAddress().getPort());}
 @AfterAll static void stop(){stub.stop(0);}
 @LocalServerPort int port;@Autowired FeedbackRepository repository;
 @BeforeEach void reset(){repository.deleteAll();registered=true;end=LocalDate.now().minusDays(1);eventStatus=200;participantStatus=200;}
 HttpResponse<String> call(String method,String path,String body)throws Exception{return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+path)).header("Content-Type","application/json").method(method,HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());}
 static String json(Object value){return new tools.jackson.databind.ObjectMapper().writeValueAsString(value);}
 HttpResponse<String> submit(String note)throws Exception{return call("POST","/api/v1/feedback",json(Map.of("eventId",1,"participantId",7,"note",new tools.jackson.databind.ObjectMapper().readTree(note),"commentaire","Good")));}
 @Test void acceptsListsAveragesCountsAndDeletes()throws Exception{
  var created=submit("5");assertThat(created.statusCode()).isEqualTo(201);assertThat(created.body()).contains("Good","date");
  assertThat(call("GET","/api/v1/feedback/event/1","").body()).contains("Good");
  assertThat(new tools.jackson.databind.ObjectMapper().readTree(call("GET","/api/v1/feedback/event/1/average","").body()).get("averageRating").asDouble()).isEqualTo(5);
  assertThat(new tools.jackson.databind.ObjectMapper().readTree(call("GET","/api/v1/feedback/event/1/count","").body()).get("count").asInt()).isEqualTo(1);
  long id=new tools.jackson.databind.ObjectMapper().readTree(created.body()).get("id").asLong();
  assertThat(call("DELETE","/api/v1/feedback/"+id,"").statusCode()).isEqualTo(204);
  assertThat(new tools.jackson.databind.ObjectMapper().readTree(call("GET","/api/v1/feedback/event/1/average","").body()).get("averageRating").asDouble()).isZero();
 }
 @Test void rejectsEveryNonIntegralOrOutOfRangeRating()throws Exception{
  for(String note:List.of("0","6","2.5","\"5\"","true","null","2147483648"))assertThat(submit(note).statusCode()).as(note).isEqualTo(400);
  assertThat(repository.count()).isZero();
 }
 @Test void rejectsUnfinishedAndUnregistered()throws Exception{
  end=LocalDate.now(ZoneId.of("Africa/Tunis"));assertThat(submit("3").statusCode()).isEqualTo(400);
  end=LocalDate.now().minusDays(1);registered=false;assertThat(submit("3").statusCode()).isEqualTo(400);assertThat(repository.count()).isZero();
 }
 @Test void dependencyFailuresAndMissingIdentitiesNeverWrite()throws Exception{
  eventStatus=404;assertThat(submit("3").statusCode()).isEqualTo(404);eventStatus=200;
  participantStatus=404;assertThat(submit("3").statusCode()).isEqualTo(404);
  participantStatus=503;assertThat(submit("3").statusCode()).isEqualTo(503);participantStatus=200;
  eventStatus=503;assertThat(submit("3").statusCode()).isEqualTo(503);assertThat(repository.count()).isZero();
 }
 @Test void concurrentDuplicatesCommitExactlyOne()throws Exception{
  var pool=Executors.newFixedThreadPool(2);var ready=new CountDownLatch(2);var go=new CountDownLatch(1);
  try{Callable<Integer> work=()->{ready.countDown();go.await();return submit("4").statusCode();};var a=pool.submit(work);var b=pool.submit(work);ready.await();go.countDown();assertThat(List.of(a.get(10,TimeUnit.SECONDS),b.get(10,TimeUnit.SECONDS))).containsExactlyInAnyOrder(201,409);assertThat(repository.count()).isEqualTo(1);}finally{pool.shutdownNow();}
 }
 @Test void databaseConstraintRejectsBypassAndSwaggerIsAvailable()throws Exception{
  repository.saveAndFlush(new tn.fst.feedback.domain.Feedback(1,7,3,null,Instant.now()));
  assertThatThrownBy(()->repository.saveAndFlush(new tn.fst.feedback.domain.Feedback(1,7,5,null,Instant.now()))).isInstanceOf(org.springframework.dao.DataIntegrityViolationException.class);
  assertThat(call("GET","/v3/api-docs","").statusCode()).isEqualTo(200);
 }
}
