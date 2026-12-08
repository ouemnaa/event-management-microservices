package tn.fst.events.domain;
import java.time.LocalDate;
import java.math.BigDecimal;
import jakarta.persistence.*;
@Entity
@Table(name="event")
public class Event {
 @Id public Integer idEvent;
 @Column(nullable=false,length=255) public String description;
 @Column(nullable=false) public LocalDate dateDebut;
 @Column(nullable=false) public LocalDate dateFin;
 @Column(nullable=false,precision=14,scale=2) public BigDecimal cout;
 @Version public Long version;
 @Column(unique=true,length=36) public String aggregateId;
 public Long projectionSequence;
 protected Event(){}
 public Event(String description,LocalDate debut,LocalDate fin,BigDecimal cout){this.description=description;this.dateDebut=debut;this.dateFin=fin;this.cout=cout;}
}
