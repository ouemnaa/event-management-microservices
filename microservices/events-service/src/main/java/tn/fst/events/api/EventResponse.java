package tn.fst.events.api;
import java.time.LocalDate;
import java.math.BigDecimal;
import tn.fst.events.domain.Event;
public record EventResponse(int idEvent,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){
 public static EventResponse from(Event e){return new EventResponse(e.idEvent,e.description,e.dateDebut,e.dateFin,e.cout);}
}
