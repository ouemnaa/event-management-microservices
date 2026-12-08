package tn.fst.events.cqrs;

import java.math.BigDecimal;
import java.time.LocalDate;
import org.axonframework.commandhandling.CommandHandler;
import org.axonframework.eventsourcing.EventSourcingHandler;
import org.axonframework.modelling.command.AggregateIdentifier;
import static org.axonframework.modelling.command.AggregateLifecycle.apply;
import static tn.fst.events.cqrs.EventMessages.*;

/** Axon's event-sourced repository reconstructs this aggregate; JPA never stores it. */
public class EventAggregate {
 @AggregateIdentifier private String aggregateId;
 private int eventId;
 private String description;
 private LocalDate dateDebut,dateFin;
 private BigDecimal cout;
 protected EventAggregate(){}
 @CommandHandler public EventAggregate(CreateEventCommand c){
  if(c.aggregateId()==null||c.aggregateId().isBlank()||c.eventId()<1)throw new IllegalArgumentException("Valid event identity required");
  validate(c.description(),c.dateDebut(),c.dateFin(),c.cout());
  apply(new EventCreatedEvent(c.aggregateId(),c.eventId(),c.description().trim(),c.dateDebut(),c.dateFin(),c.cout()));
 }
 @CommandHandler public void handle(UpdateEventCommand c){
  validate(c.description(),c.dateDebut(),c.dateFin(),c.cout());
  apply(new EventUpdatedEvent(aggregateId,eventId,c.description().trim(),c.dateDebut(),c.dateFin(),c.cout()));
 }
 static void validate(String description,LocalDate start,LocalDate end,BigDecimal cost){
  if(description==null||description.isBlank()||description.length()>255||start==null||end==null||end.isBefore(start)
    ||cost==null||cost.signum()<0||cost.scale()>2||cost.precision()-cost.scale()>12)
   throw new IllegalArgumentException("Invalid Event metadata: description, date range or cost");
 }
 @EventSourcingHandler public void on(EventCreatedEvent e){aggregateId=e.aggregateId();eventId=e.eventId();state(e.description(),e.dateDebut(),e.dateFin(),e.cout());}
 @EventSourcingHandler public void on(EventUpdatedEvent e){state(e.description(),e.dateDebut(),e.dateFin(),e.cout());}
 private void state(String description,LocalDate start,LocalDate end,BigDecimal cost){this.description=description;dateDebut=start;dateFin=end;cout=cost;}
}
