package tn.fst.participants;
import java.net.URI;
import java.net.http.*;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import static org.assertj.core.api.Assertions.assertThat;
@SpringBootTest(properties={"spring.config.name=isolated-test","spring.cloud.config.enabled=false","eureka.client.enabled=false",
 "spring.datasource.url=jdbc:h2:mem:participants;DB_CLOSE_DELAY=-1","spring.jpa.hibernate.ddl-auto=create-drop"},webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class ParticipantHttpTest {
 @LocalServerPort int port;
 HttpResponse<String> call(String method,String path,String body)throws Exception{return HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/api/v1/participants"+path)).header("Content-Type","application/json").method(method,HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());}
 String json(String nom,String task){return "{\"nom\":\""+nom+"\",\"prenom\":\"Emna\",\"tache\":\""+task+"\"}";}
 @Test void crudAndArchiveKeepIdentity()throws Exception{
  var created=call("POST","",json("Test","INVITE"));assertThat(created.statusCode()).isEqualTo(201);
  var mapper=new tools.jackson.databind.ObjectMapper();int id=mapper.readTree(created.body()).get("idPart").asInt();
  assertThat(call("GET","/"+id,"").body()).contains("Test","INVITE");
  assertThat(call("GET","/batch?ids="+id,"").body()).contains("Test");
  assertThat(call("PUT","/"+id,json("Updated","ORGANISATEUR")).statusCode()).isEqualTo(200);
  assertThat(call("GET","","").body()).contains("Updated","ORGANISATEUR");
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(204);
  assertThat(call("GET","/"+id,"").body()).contains("\"active\":false");
  assertThat(call("GET","","").body()).doesNotContain("Updated");
  assertThat(call("GET","?includeArchived=true","").body()).contains("Updated");
  assertThat(call("PUT","/"+id,json("Again","INVITE")).statusCode()).isEqualTo(409);
  assertThat(call("DELETE","/"+id,"").statusCode()).isEqualTo(204);
 }
 @Test void rejectsInvalidInputAndMissingIdentity()throws Exception{
  assertThat(call("POST","",json(" ","INVITE")).statusCode()).isEqualTo(400);
  assertThat(call("POST","",json("Test","UNKNOWN")).statusCode()).isEqualTo(400);
  assertThat(call("POST","","{}").statusCode()).isEqualTo(400);
  assertThat(call("GET","/2147483647","").statusCode()).isEqualTo(404);
  assertThat(call("DELETE","/2147483647","").statusCode()).isEqualTo(404);
 }
 @Test void openApiDescribesActualContracts()throws Exception{
  var response=HttpClient.newHttpClient().send(HttpRequest.newBuilder(URI.create("http://localhost:"+port+"/v3/api-docs")).build(),HttpResponse.BodyHandlers.ofString());
  assertThat(response.statusCode()).isEqualTo(200);assertThat(response.body()).contains("/api/v1/participants","ParticipantWriteRequest","tache","409","gatewayBasic");
 }
}
