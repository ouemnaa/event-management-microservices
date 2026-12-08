package tn.fst.participants.domain;
import jakarta.persistence.*;
@Entity
@Table(name="participant")
public class Participant {
 @Id @GeneratedValue(strategy=GenerationType.IDENTITY) public Integer idPart;
 @Column(nullable=false,length=255) public String nom;
 @Column(nullable=false,length=255) public String prenom;
 @Enumerated(EnumType.STRING) @Column(nullable=false,length=32) public Tache tache;
 @Column(nullable=false) public boolean active=true;
 @Version public long version;
 protected Participant() {}
 public Participant(String nom,String prenom,Tache tache){this.nom=nom;this.prenom=prenom;this.tache=tache;}
}
