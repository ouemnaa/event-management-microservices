package tn.fst.gateway;
import java.util.*;
import org.springframework.web.bind.annotation.*;

@RestController
public class GatewayDocumentationController {
 /** Reuse the already installed Swagger UI assets. Central documentation is read-only. */
 @GetMapping("/v3/api-docs/swagger-config") public Map<String,Object> configuration(){
  return Map.of("urls",List.of("events","participants","logistics","feedback","statistics","consumer").stream()
   .map(name->Map.of("name",name,"url","/openapi/"+name)).toList(),"supportedSubmitMethods",List.of(),"persistAuthorization",false,"validatorUrl","");
 }
}
