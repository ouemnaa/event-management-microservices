package tn.fst.events.cqrs;

import java.math.BigDecimal;
import java.time.LocalDate;
import org.axonframework.modelling.command.TargetAggregateIdentifier;
import org.axonframework.serialization.Revision;

public final class EventMessages {
 private EventMessages(){}
 public record CreateEventCommand(@TargetAggregateIdentifier String aggregateId,int eventId,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){}
 public record UpdateEventCommand(@TargetAggregateIdentifier String aggregateId,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){}
 @Revision("1")
 public record EventCreatedEvent(String aggregateId,int eventId,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){}
 @Revision("1")
 public record EventUpdatedEvent(String aggregateId,int eventId,String description,LocalDate dateDebut,LocalDate dateFin,BigDecimal cout){}
 public record FindEventQuery(int eventId){}
 public record ListEventsQuery(){}
}
