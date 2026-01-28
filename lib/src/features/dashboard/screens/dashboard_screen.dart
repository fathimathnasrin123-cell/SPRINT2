import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import '../../appointments/screens/live_queue_screen.dart';
import '../../appointments/screens/appointment_booking_screen.dart';
import '../../appointments/screens/staff_appointments_screen.dart';
import 'package:provider/provider.dart';
import '../../auth/services/auth_provider.dart';
import '../../auth/models/user_model.dart';
import '../../settings/screens/settings_screen.dart';
import 'package:carenow/l10n/app_localizations.dart';
import '../../appointments/data/doctor_data.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../appointments/models/appointment_model.dart';
import '../../appointments/services/appointment_service.dart';
import '../../notifications/screens/notification_list_screen.dart';
import '../../sos/services/sos_service.dart'; 
import '../../../core/services/sound_service.dart';
import 'dart:math'; // Added for min
// import 'package:carenow/src/core/services/emergency_service.dart'; // Deprecated


class DashboardScreenWrapper extends StatelessWidget {
  const DashboardScreenWrapper({super.key});
  @override
  Widget build(BuildContext context) {
    // Check role, return appropriate scaffold
    // Use select to avoid rebuilding the entire dashboard if other AuthProvider properties change
    final userRole = context.select((AuthProvider p) => p.currentUser?.role);
    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;

    if (user == null || userRole == null) {
      return const Scaffold(body: Center(child: Text("Not Authorized")));
    }

    switch (userRole) {
      case UserRole.elderly:
        return const ElderlyDashboard();
      case UserRole.caregiver:
        return const CaregiverDashboard();
      case UserRole.hospitalStaff:
        return const StaffDashboard();
      case UserRole.volunteer:
        return const VolunteerDashboard();
      default:
        return const Scaffold(body: Center(child: Text("Unknown Role")));
    }
  }
}

// --------------------- ELDERLY DASHBOARD ---------------------
class ElderlyDashboard extends StatefulWidget {
  const ElderlyDashboard({super.key});

  @override
  State<ElderlyDashboard> createState() => _ElderlyDashboardState();
}

class _ElderlyDashboardState extends State<ElderlyDashboard> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _sosStream;
  String? _userId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
    
    if (user != null && _userId != user.id) {
      _userId = user.id;
      _sosStream = SOSService().getUserSOSStream(user.id);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.myCare),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_active),
            tooltip: "Test Notification",
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationListScreen()));
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          )
        ],
      ),
      body: Column(
        children: [
          _SOSStatusBox(sosStream: _sosStream),
          const _AppointmentStatusBox(),
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              padding: const EdgeInsets.all(16),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              children: [
                _BigCard(icon: Icons.medication, label: l10n.medication, color: Colors.blueAccent),
                _BigCard(
                   icon: Icons.calendar_month, 
                   label: l10n.appointments, 
                   color: Colors.green,
                   onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AppointmentBookingScreen())),
                ),
                // Wrap Emergency Button in StreamBuilder to Check Active Status
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _sosStream,
                  builder: (context, snapshot) {
                     bool isSOSActive = false;
                     if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                        final sos = snapshot.data!.docs.first.data();
                        final status = (sos['status'] as String).toUpperCase();
                        if (status == 'PENDING') {
                           isSOSActive = true;
                        } else {
                           Timestamp? response = sos['responseTimestamp'];
                           if (response != null) {
                              // Persist for 60 minutes
                              if (DateTime.now().difference(response.toDate()).inMinutes.abs() < 60) {
                                  isSOSActive = true;
                              }
                           } else {
                              // If response is null but status implies active, keep active
                              isSOSActive = true;
                           }
                        }
                     }

                     return _BigCard(
                       icon: Icons.call, 
                       label: l10n.emergency, 
                       color: isSOSActive ? Colors.grey : Colors.red,
                       onTap: () {
                          if (isSOSActive) {
                             ScaffoldMessenger.of(context).showSnackBar(
                               SnackBar(content: Text("Emergency Request Active. Please wait."))
                             );
                          } else {
                             _showEmergencyConfirmation(context, l10n);
                          }
                       },
                     );
                  }
                ),
                _BigCard(icon: Icons.person, label: l10n.myDetails, color: Colors.orange),
                _BigCard(
                   icon: Icons.queue_play_next, 
                   label: l10n.liveQueue, 
                   color: Colors.purple,
                   onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LiveQueueScreen(isStaff: false))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  void _showEmergencyConfirmation(BuildContext context, AppLocalizations l10n) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(children: [const Icon(Icons.warning, color: Colors.red), const SizedBox(width: 8), Text(l10n.emergencyConfirmation)]), 
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.confirmEmergency),
            const SizedBox(height: 12),
            Text(
              l10n.emergencyDisclaimer,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context), // Cancel
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
               Navigator.pop(context);
               final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
               if (user != null) {
                  SOSService().triggerSOS(role: 'elderly');
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.emergencyAlertSent), backgroundColor: Colors.red)
                  );
                  // Success feedback handled
               }
            },
            child: Text(l10n.confirm),
          )
        ],
      ),
    );
  }
}

class _BigCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _BigCard({required this.icon, required this.label, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color.withOpacity(0.1),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: color.withOpacity(0.2))),
      child: InkWell(
        onTap: onTap ?? () {},
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: color),
            const SizedBox(height: 12),
            Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

}

class _HospitalAccessCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final user = Provider.of<AuthProvider>(context).currentUser;
    final l10n = AppLocalizations.of(context)!;
    String label = l10n.requestHospitalAccess;
    Color color = Colors.purple;
    VoidCallback? onTap = () {
      Provider.of<AuthProvider>(context, listen: false).requestHospitalAccess();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.accessRequested)));
    };

    if (user?.hospitalAccessStatus == 'pending') {
      label = l10n.accessPending;
      color = Colors.orange;
      onTap = null;
    } else if (user?.hospitalAccessStatus == 'approved') {
      label = l10n.accessApproved;
      color = Colors.green;
      onTap = null;
    }

    return Card(
      color: color.withOpacity(0.1),
      elevation: 0,
       shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: color.withOpacity(0.2))),
      child: InkWell(
        onTap: () {
            // Navigate "inside" to request appointment/access
            Navigator.push(context, MaterialPageRoute(builder: (_) => const HospitalAccessScreen()));
        },
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_hospital, size: 48, color: color),
            const SizedBox(height: 12),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

class HospitalAccessScreen extends StatelessWidget {
  const HospitalAccessScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final user = Provider.of<AuthProvider>(context).currentUser;
    final status = user?.hospitalAccessStatus;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.hospitalAccess)),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (status == 'pending') ...[
               const Icon(Icons.access_time, size: 80, color: Colors.orange),
               const SizedBox(height: 16),
               Text(l10n.accessPending, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            ] else if (status == 'approved') ...[
               const Icon(Icons.check_circle, size: 80, color: Colors.green),
               const SizedBox(height: 16),
               Text(l10n.accessApproved, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
               const SizedBox(height: 20),
               ElevatedButton(
                 onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AppointmentBookingScreen())), 
                 child: Text(l10n.appointments)
               )
            ] else ...[
               const Icon(Icons.local_hospital, size: 80, color: Colors.blue),
               const SizedBox(height: 16),
               Text(l10n.requestHospitalAccess, style: const TextStyle(fontSize: 20)),
               const SizedBox(height: 20),
               ElevatedButton(
                 onPressed: () {
                   Provider.of<AuthProvider>(context, listen: false).requestHospitalAccess();
                   ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.accessRequested)));
                 },
                 child: Text(l10n.sendRequest),
               ),
            ]
          ],
        ),
      ),
    );
  }
}

// --------------------- CAREGIVER DASHBOARD ---------------------
class CaregiverDashboard extends StatefulWidget {
  const CaregiverDashboard({super.key});

  @override
  State<CaregiverDashboard> createState() => _CaregiverDashboardState();
}

class _CaregiverDashboardState extends State<CaregiverDashboard> {
  @override
  void initState() {
    super.initState();
    // Initial fetch if empty
    WidgetsBinding.instance.addPostFrameCallback((_) {
       final provider = Provider.of<AuthProvider>(context, listen: false);
       if (provider.linkedProfiles.isEmpty) {
          provider.fetchLinkedElderlyProfiles();
       }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Consumer<AuthProvider>(
      builder: (context, authProvider, child) {
         final linkedElderly = authProvider.linkedProfiles;
         final linkedIds = linkedElderly.map((e) => e.id).toList();

         return Scaffold(
                appBar: AppBar(
                  title: Text(l10n.caregiverFamily),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.settings),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    )
                  ],
                ),
                body: linkedElderly.isEmpty 
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.link_off, size: 64, color: Colors.grey),
                          const SizedBox(height: 16),
                          Text(l10n.noElderlyLinked, style: const TextStyle(fontSize: 18)),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                            child: Text(l10n.manageLinkedElderly),
                          )
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: linkedElderly.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 16),
                      itemBuilder: (context, index) {
                        final patient = linkedElderly[index];
                        
                        // Watch SOS Status for specific patient
                        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: SOSService().getUserSOSStream(patient.id),
                          builder: (context, sosSnapshot) {
                            bool isEmergency = false;
                            if (sosSnapshot.hasData && sosSnapshot.data!.docs.isNotEmpty) {
                               final activeSOS = sosSnapshot.data!.docs.first.data();
                               if (activeSOS['status'] == 'PENDING') {
                                  isEmergency = true;
                               }
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      patient.name,
                                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    if (isEmergency) ...[
                                       const Spacer(),
                                       Container(
                                         padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                         decoration: BoxDecoration(
                                           color: Colors.red,
                                           borderRadius: BorderRadius.circular(20),
                                           boxShadow: const [BoxShadow(color: Colors.redAccent, blurRadius: 8)]
                                         ),
                                         child: Row(
                                           children: [
                                              const Icon(Icons.warning, color: Colors.white, size: 16),
                                              const SizedBox(width: 4),
                                              Text(l10n.emergency.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                           ],
                                         ),
                                       )
                                    ]
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Card(
                                  elevation: isEmergency ? 8 : 4,
                                  color: isEmergency ? Colors.red.shade50 : null,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: isEmergency ? const BorderSide(color: Colors.red, width: 2) : BorderSide.none
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(16.0),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                         Row(
                                           mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                           children: [
                                              Row(
                                                children: [
                                                  const Icon(Icons.medical_services, color: Colors.blue),
                                                  const SizedBox(width: 8),
                                                  Text(l10n.condition, style: const TextStyle(fontWeight: FontWeight.bold)),
                                                ],
                                              ),
                                              if (!isEmergency) // Hide manual SOS if already active
                                              ElevatedButton.icon(
                                                onPressed: () => _showCaregiverEmergencyConfirmation(context, patient),
                                                icon: const Icon(Icons.warning, size: 16),
                                                label: const Text("SOS"),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: Colors.red, 
                                                  foregroundColor: Colors.white, 
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
                                                ),
                                              )
                                           ],
                                         ),
                                         const SizedBox(height: 8),
                                         Text(patient.conditions.isNotEmpty ? patient.conditions : l10n.noConditions, style: const TextStyle(fontSize: 16)),
                                         const Divider(height: 24),
                                         Row(
                                           children: [
                                             const Icon(Icons.medication, color: Colors.red),
                                             const SizedBox(width: 8),
                                             Text(l10n.medicines, style: const TextStyle(fontWeight: FontWeight.bold)),
                                           ],
                                         ),
                                         Text(patient.medicines.isNotEmpty ? patient.medicines : l10n.noMedicines, style: const TextStyle(fontSize: 16)),
                                         const Divider(height: 24),
                                         Row(
                                           children: [
                                             const Icon(Icons.access_time, color: Colors.orange),
                                             const SizedBox(width: 8),
                                             Text(l10n.medicineTiming, style: const TextStyle(fontWeight: FontWeight.bold)),
                                           ],
                                         ),
                                         Text(patient.medicineTiming.isNotEmpty ? patient.medicineTiming : l10n.noTiming, style: const TextStyle(fontSize: 16)),
                                         
                                         const Divider(height: 24),
                                         StreamBuilder<QuerySnapshot>(
                                            stream: FirebaseFirestore.instance.collection('appointments')
                                                .where('patientId', isEqualTo: patient.id)
                                                .where('status', whereIn: ['pending', 'approved', 'serving'])
                                                .snapshots(),
                                            builder: (context, snapshot) {
                                               bool hasActive = false;
                                               String statusText = "";
                                               int token = 0;
                                               String doctor = "";
                   
                                               if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
                                                  final now = DateTime.now();
                                                  final today = DateTime(now.year, now.month, now.day);
                                                  final activeDocs = snapshot.data!.docs.where((d) {
                                                      final ad = (d.data() as Map<String, dynamic>)['appointmentDate'] as Timestamp;
                                                      final dDate = ad.toDate();
                                                      return !DateTime(dDate.year, dDate.month, dDate.day).isBefore(today);
                                                  }).toList();
                   
                                                  if (activeDocs.isNotEmpty) {
                                                      hasActive = true;
                                                      final docData = activeDocs.first.data() as Map<String, dynamic>;
                                                      statusText = (docData['status'] as String).toUpperCase();
                                                      token = docData['tokenNumber'] ?? 0;
                                                      doctor = docData['doctorName'] ?? "Unknown";
                                                  }
                                               }
                   
                                               if (hasActive) {
                                                   return Container(
                                                      padding: const EdgeInsets.all(12),
                                                      decoration: BoxDecoration(
                                                        color: Colors.blue.shade50,
                                                        borderRadius: BorderRadius.circular(8),
                                                        border: Border.all(color: Colors.blue.shade200)
                                                      ),
                                                      child: Column(
                                                        children: [
                                                          Text("${AppLocalizations.of(context)!.activeAppointment}: $statusText", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                                                          if (token > 0)
                                                            Text("${AppLocalizations.of(context)!.token}: $token", style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.purple)),
                                                          Text("${AppLocalizations.of(context)!.doctor}: $doctor"),
                                                          const SizedBox(height: 8),
                                                          Text(AppLocalizations.of(context)!.pleaseWaitForCompletion, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                                                        ],
                                                      ),
                                                   );
                                               } else {
                                                   return SizedBox(
                                                     width: double.infinity,
                                                     child: ElevatedButton.icon(
                                                       onPressed: () {
                                                         Navigator.push(context, MaterialPageRoute(builder: (_) => AppointmentBookingScreen(
                                                           targetPatientId: patient.id,
                                                           targetPatientName: patient.name,
                                                         )));
                                                       },
                                                       icon: const Icon(Icons.calendar_month),
                                                       label:  Text(AppLocalizations.of(context)!.appointments), 
                                                       style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                                                     ),
                                                   );
                                               }
                                            }
                                         )
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }
                        );
                      },
                    ),
                floatingActionButton: FloatingActionButton(
                  onPressed: () {},
                  child: const Icon(Icons.add_task),
                ),
             );
      },
    );
  }


  void _showCaregiverEmergencyConfirmation(BuildContext context, User patient) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Row(children: [Icon(Icons.warning, color: Colors.red), SizedBox(width: 8), Text("Emergency for Patient")]), 
        content: Text("Are you sure you want to raise an emergency alert for ${patient.name}?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancel")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
               Navigator.pop(context);
               SOSService().triggerSOS(role: 'caregiver', overrideUserId: patient.id);
               ScaffoldMessenger.of(context).showSnackBar(
                 SnackBar(content: Text("Emergency Alert Sent for ${patient.name}!"), backgroundColor: Colors.red)
               );
            },
            child: const Text("Confirm"),
          )
        ],
      ),
    );
  }
}

// --------------------- STAFF DASHBOARD ---------------------
class StaffDashboard extends StatefulWidget {
  const StaffDashboard({super.key});

  @override
  State<StaffDashboard> createState() => _StaffDashboardState();
}

class _StaffDashboardState extends State<StaffDashboard> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchController = TextEditingController();
  // List<Map<String, String>> _allPatients = [ ... ]; // Removed Mock Data
  List<Map<String, String>> _filteredPatients = [];

  @override
  // Timer? _soundTimer; // Moved
  // StreamSubscription? _emergencySub; // Moved

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    // Initial fetch if empty
    WidgetsBinding.instance.addPostFrameCallback((_) {
       final provider = Provider.of<AuthProvider>(context, listen: false);
       if (provider.linkedProfiles.isEmpty) {
          provider.fetchLinkedElderlyProfiles();
       }
    });
    // Sound logic moved to GlobalSystemManager
  }

  void _onSearchChanged() {
    setState(() {}); // Trigger rebuild to filter stream
  }


  @override
  void dispose() {
    _searchController.dispose();
    // _emergencySub?.cancel();
    // _stopEmergencySound();
    super.dispose();
  }

  // void _startEmergencySound() { ... } // Removed
  // void _stopEmergencySound() { ... } // Removed

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Stack(
      children: [
        Scaffold(
          key: _scaffoldKey,
          appBar: AppBar(
            title: Text(l10n.staffPortal),
             actions: [
                IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.large(
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const StaffAppointmentsScreen()));
            },
            child: const Icon(Icons.calendar_today),
          ),
          body: Column(
            children: [
              // Search Field
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: l10n.searchByUniqueId,
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              // Patient List
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: Provider.of<AuthProvider>(context, listen: false).getPatientsStream(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(child: Text("Error: ${snapshot.error}"));
                    }
                    
                    final allPatients = snapshot.data ?? [];
                    
                    // Filter
                    final query = _searchController.text.trim();
                    final patients = query.isEmpty 
                        ? allPatients 
                        : allPatients.where((p) => (p['uniqueId'] ?? '').toString().contains(query)).toList();

                    if (patients.isEmpty) {
                       return Center(child: Text(l10n.profileNotFound, style: const TextStyle(fontSize: 18, color: Colors.grey)));
                    }

                    return ListView.builder(
                        itemCount: patients.length,
                        itemBuilder: (context, index) {
                          final p = patients[index];
                          final isPending = p['hospitalAccessStatus'] == 'pending';
                          final isApproved = p['hospitalAccessStatus'] == 'approved';

                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: ExpansionTile(
                              leading: CircleAvatar(child: Text((p['name'] ?? 'U')[0])),
                              title: Text(p['name'] ?? l10n.unknown, style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(p['uniqueId'] ?? l10n.noId),
                              trailing: isPending 
                                  ? Chip(label: Text(l10n.request), backgroundColor: Colors.orangeAccent)
                                  : (isApproved ? const Icon(Icons.check_circle, color: Colors.green) : null),
                              children: [
                                 Padding(
                                   padding: const EdgeInsets.all(16.0),
                                   child: Column(
                                     crossAxisAlignment: CrossAxisAlignment.stretch,
                                     children: [
                                       Text("${l10n.condition}: ${p['conditions'] ?? l10n.notAvailable}"), 
                                       Text("${l10n.medicines}: ${p['medicines'] ?? l10n.notAvailable}"), 
                                       const SizedBox(height: 10),
                                       if (isPending)
                                         Row(
                                           mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                           children: [
                                              ElevatedButton(
                                                onPressed: () => Provider.of<AuthProvider>(context, listen: false).updateHospitalAccess(p['uid'], 'approved'),
                                                style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                                                child: Text(l10n.approve),
                                              ),
                                              ElevatedButton(
                                                onPressed: () => Provider.of<AuthProvider>(context, listen: false).updateHospitalAccess(p['uid'], 'rejected'),
                                                style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                                                child: Text(l10n.reject),
                                              ),
                                           ],
                                         )
                                     ],
                                   ),
                                 )
                              ],
                            ),
                          );
                        },
                      );
                  },
                ),
              ),
            ],
          ),
        ),
        
        // --- EMERGENCY OVERLAY (PERSISTENT & BLOCKING) ---
        // --- EMERGENCY OVERLAY REMOVED (Handled by GlobalSystemManager) ---

      ],
    );
  }
}

class _EmergencyInfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _EmergencyInfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
           Text(label, style: TextStyle(color: Colors.grey.shade600, fontWeight: FontWeight.w600, fontSize: 12)),
           Text(value, style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13)),
        ],
      ),
    );
  }
}

// --------------------- VOLUNTEER DASHBOARD ---------------------
class VolunteerDashboard extends StatelessWidget {
  const VolunteerDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.volunteerHub),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
          )
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.volunteer_activism, size: 80, color: Theme.of(context).primaryColor),
            const SizedBox(height: 24),
            Text(
              l10n.welcomeVolunteer,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Text(l10n.thankYouVolunteer),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: () {
                // Future implementation
              },
              child: Text(l10n.viewAvailableTasks),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppointmentStatusBox extends StatelessWidget {
  const _AppointmentStatusBox();

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<AuthProvider>(context).currentUser;
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    
    if (user == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('appointments')
          .where('patientId', isEqualTo: user.id)
          .where('status', whereIn: ['pending', 'approved', 'serving', 'waiting', 'rejected', 'completed'])
          .limit(10)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
           return const SizedBox(height: 100, child: Center(child: CircularProgressIndicator()));
        }

        final docs = snapshot.data?.docs ?? [];
        final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

        final validDocs = docs.where((doc) {
           final data = doc.data() as Map<String, dynamic>;
           final aptDate = (data['appointmentDate'] as Timestamp).toDate();
           final aptDay = DateTime(aptDate.year, aptDate.month, aptDate.day);
           return !aptDay.isBefore(today);
        }).toList();

        validDocs.sort((a, b) {
           final sA = (a.data() as Map)['status'];
           final sB = (b.data() as Map)['status'];
           if (sA == 'approved' || sA == 'serving') return -1;
           if (sB == 'approved' || sB == 'serving') return 1;
           if (sA == 'pending') return -1;
           if (sB == 'pending') return 1;
           return 0;
        });

        // CASE 1: No Appointment Taken (Empty or Expired)
        if (validDocs.isEmpty) {
           return Container(
             margin: const EdgeInsets.all(16),
             padding: const EdgeInsets.all(20),
             width: double.infinity,
             decoration: BoxDecoration(
               color: Colors.grey.shade200,
               borderRadius: BorderRadius.circular(16),
             ),
             child: Column(
               children: [
                 const Icon(Icons.calendar_today, color: Colors.grey, size: 40),
                 const SizedBox(height: 10),
                 Text(
                   "0 ${l10n.appointments}", 
                   style: const TextStyle(fontSize: 18, color: Colors.grey, fontWeight: FontWeight.bold),
                 ),
                 Text(l10n.noAppointmentTaken, style: const TextStyle(color: Colors.grey)), 
               ],
             ),
           );
        }

        // Active Appointment Exists
        final docVal = validDocs.first;
        final data = docVal.data() as Map<String, dynamic>;
        final status = data['status'];
        final doctorEn = data['doctorName'] ?? 'Unknown';
        final deptEn = data['department'] ?? 'General';
        final date = (data['appointmentDate'] as Timestamp).toDate();
        final dateStr = DateFormat('EEEE, MMM d, yyyy', locale).format(date); // Localized Date
        final token = data['tokenNumber']?.toString() ?? '0';
        
        final doctorName = DoctorData.getDoctorName(doctorEn, locale);
        final department = DoctorData.getDoctorDepartment(deptEn, locale);

        // Define Styling based on Status
        Color bgColor;
        Color borderColor;
        Color textColor;
        String statusText;
        IconData icon;
        bool showToken = false;

        if (status == 'pending') {
           bgColor = Colors.orange.shade50;
           borderColor = Colors.orange.shade200;
           textColor = Colors.orange.shade800;
           statusText = l10n.requestSentPending;
           icon = Icons.hourglass_top;
        } else if (status == 'rejected') {
           bgColor = Colors.red.shade50;
           borderColor = Colors.red.shade200;
           textColor = Colors.red.shade800;
           statusText = l10n.appointmentRejected;
           icon = Icons.cancel;
        } else if (status == 'approved' || status == 'serving' || status == 'waiting') {
           bgColor = Colors.green.shade50;
           borderColor = Colors.green.shade200;
           textColor = Colors.green.shade800;
           statusText = l10n.approved; // Or specific status like serving
           icon = Icons.check_circle;
           showToken = true;
        } else {
           bgColor = Colors.grey.shade100;
           borderColor = Colors.grey.shade300;
           textColor = Colors.grey.shade700;
           statusText = _getStatusLoc(status, l10n);
           icon = Icons.info;
        }

        return Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
               Row(
                 crossAxisAlignment: CrossAxisAlignment.start,
                 children: [
                   Icon(icon, color: textColor, size: 28),
                   const SizedBox(width: 12),
                   Expanded(
                     child: Column(
                       crossAxisAlignment: CrossAxisAlignment.start,
                       children: [
                         Text(
                           statusText, 
                           style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor)
                         ),
                         const SizedBox(height: 8),
                         if (showToken) ...[
                            Text(
                              "${l10n.yourToken}: $token",
                              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: textColor)
                            ),
                            const SizedBox(height: 8),
                         ],
                         Text(doctorName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
                         Text(department, style: TextStyle(color: Colors.grey.shade700, fontSize: 14)),
                         const SizedBox(height: 4),
                         Text("${l10n.date}: $dateStr", style: TextStyle(fontWeight: FontWeight.w600, color: Colors.grey.shade800)),
                       ],
                     ),
                   ),
                 ],
               ),
            ],
          ),
        );
      },
    );
  }
  String _getStatusLoc(String? status, AppLocalizations l10n) {
    if (status == 'pending') return l10n.pending;
    if (status == 'approved') return l10n.approved;
    if (status == 'rejected') return l10n.rejected;
    if (status == 'serving') return l10n.nowServing;
    if (status == 'completed') return l10n.complete;
    return status ?? l10n.unknown;
  }
}

class _StaffRightPanel extends StatelessWidget {
  const _StaffRightPanel();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    
    return Column(
      children: [
        // 1. Live Queue Section
        Expanded(
          flex: 6, // 60% height
          child: Column(
            children: [
               Container(
                 padding: const EdgeInsets.all(12),
                 color: Colors.teal.shade700,
                 width: double.infinity,
                 child: Row(
                   children: [
                     const Icon(Icons.queue, color: Colors.white),
                     const SizedBox(width: 8),
                     Text(l10n.liveQueue, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                   ],
                 ),
               ),
               Expanded(child: _LiveQueueSection()),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 2),
        // 2. Requests Section
        Expanded(
          flex: 4, // 40% height
          child: Column(
            children: [
               Container(
                 padding: const EdgeInsets.all(12),
                 color: Colors.orange.shade700,
                 width: double.infinity,
                 child: Row(
                   children: [
                     const Icon(Icons.notification_important, color: Colors.white),
                     const SizedBox(width: 8),
                     Text(l10n.appointmentRequests, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                   ],
                 ),
               ),
               Expanded(child: _RequestsSection()),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveQueueSection extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final appointmentService = AppointmentService();
    // Assuming we are viewing today's queue
    final today = DateTime.now();
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;

    return StreamBuilder<List<AppointmentModel>>(
      stream: appointmentService.getLiveQueue(today),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        
        final allAppointments = snapshot.data ?? [];
        if (allAppointments.isEmpty) {
           return Center(child: Text(l10n.noActiveQueue));
        }

        // Logic (Same as LiveQueueScreen but condensed)
        final serving = allAppointments.where((a) => a.status == AppointmentStatus.serving).toList();
        AppointmentModel? current = serving.isNotEmpty ? serving.first : null;
        
        if (current == null) {
           final pending = allAppointments.where((a) => a.status == AppointmentStatus.pending).toList();
           if (pending.isNotEmpty) current = pending.first;
        }

        final upcoming = current != null 
            ? allAppointments.where((a) => a.status == AppointmentStatus.pending && a.id != current!.id).toList()
            : [];

        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (current != null) ...[
               Text(l10n.nowServing, style: GoogleFonts.outfit(fontWeight: FontWeight.bold, color: Colors.grey)),
               const SizedBox(height: 8),
               Container(
                 padding: const EdgeInsets.all(16),
                 decoration: BoxDecoration(
                   color: Colors.white,
                   borderRadius: BorderRadius.circular(12),
                   boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                   border: Border.all(color: Colors.teal.shade200, width: 2),
                 ),
                 child: Column(
                   children: [
                     Text("#${current.tokenNumber}", style: GoogleFonts.outfit(fontSize: 48, fontWeight: FontWeight.bold, color: Colors.teal)),
                     Text(DoctorData.getDoctorName(current.doctorName, locale), style: const TextStyle(fontWeight: FontWeight.bold)),
                     Text(DoctorData.getDoctorDepartment(current.department, locale)),
                     const Divider(),
                     Row(
                       mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                       children: [
                        if (current.status == AppointmentStatus.serving)
                          ElevatedButton.icon(
                            onPressed: () => appointmentService.updateStatus(current!.id, AppointmentStatus.completed),
                            icon: const Icon(Icons.check),
                            label: Text(l10n.complete),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                          )
                        else
                          ElevatedButton.icon(
                            onPressed: () => appointmentService.updateStatus(current!.id, AppointmentStatus.serving),
                            icon: const Icon(Icons.notifications_active),
                            label: Text(l10n.callToken),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
                          )
                       ],
                     )
                   ],
                 ),
               ),
            ],
            const SizedBox(height: 16),
            Text(l10n.upNext, style: GoogleFonts.outfit(fontWeight: FontWeight.bold, color: Colors.grey)),
            const SizedBox(height: 8),
            ...upcoming.map((apt) => Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.teal.shade50,
                  child: Text("${apt.tokenNumber}"),
                ),
                title: Text(DoctorData.getDoctorName(apt.doctorName, locale)),
                subtitle: Text(DoctorData.getDoctorDepartment(apt.department, locale)),
                trailing: const Icon(Icons.access_time, size: 16),
              ),
            )),
          ],
        );
      },
    );
  }
}

class _RequestsSection extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final appointmentService = AppointmentService();
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final user = Provider.of<AuthProvider>(context).currentUser;

    return StreamBuilder<List<AppointmentModel>>(
      stream: appointmentService.getPendingAppointments(),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) {
           return Center(child: Text(l10n.noPendingAppointments));
        }
        
        final appointments = snapshot.data!;
        
        return ListView.separated(
          itemCount: appointments.length,
          padding: const EdgeInsets.all(12),
          separatorBuilder: (_,__) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
             final apt = appointments[index];
             final doctorName = DoctorData.getDoctorName(apt.doctorName, locale);

             return Card(
               elevation: 2,
               child: Padding(
                 padding: const EdgeInsets.all(12.0),
                 child: Column(
                   crossAxisAlignment: CrossAxisAlignment.start,
                   children: [
                     // Show Patient Name as requested
                     Text(apt.patientName ?? apt.patientId, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                     Text("$doctorName - ${DoctorData.getDoctorDepartment(apt.department, locale)}"),
                     Text(DateFormat('MMM dd').format(apt.appointmentDate), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                     const SizedBox(height: 8),
                     Row(
                       mainAxisAlignment: MainAxisAlignment.end,
                       children: [
                         TextButton(
                           onPressed: () => appointmentService.updateStatus(apt.id, AppointmentStatus.rejected, staffId: user?.id),
                           child: Text(l10n.reject, style: const TextStyle(color: Colors.red)),
                         ),
                         const SizedBox(width: 8),
                         ElevatedButton(
                           onPressed: () => appointmentService.updateStatus(apt.id, AppointmentStatus.approved, staffId: user?.id),
                           style: ElevatedButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
                           child: Text(l10n.approve),
                         ),
                       ],
                     )
                   ],
                 ),
               ),
             );
          },
        );
      },
    );
  }
}

class _SOSStatusBox extends StatefulWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>>? sosStream;
  const _SOSStatusBox({super.key, this.sosStream});

  @override
  State<_SOSStatusBox> createState() => _SOSStatusBoxState();
}

class _SOSStatusBoxState extends State<_SOSStatusBox> {
  Timer? _soundTimer;
  final Set<String> _handledStatuses = {};
  bool _isSilenced = false;

  @override
  void dispose() {
    _soundTimer?.cancel();
    SoundService.stopLoop();
    super.dispose();
  }

  void _triggerSound(String statusKey) {
     if (_handledStatuses.contains(statusKey)) return;
     if (_isSilenced) return;
     _handledStatuses.add(statusKey);
     
     WidgetsBinding.instance.addPostFrameCallback((_) {
        // Play exactly 3 times for Elderly
        SoundService.playSOSXTimes(3);
     });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.sosStream == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: widget.sosStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
           if (snapshot.connectionState == ConnectionState.waiting) return const SizedBox.shrink();
           WidgetsBinding.instance.addPostFrameCallback((_) => SoundService.stopLoop());
           return const SizedBox.shrink();
        }

        // Standard stable sorting
        final docs = snapshot.data!.docs.toList();
        docs.sort((a, b) {
          final tA = (a.data()['timestamp'] as Timestamp?)?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
          final tB = (b.data()['timestamp'] as Timestamp?)?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
          return tB.compareTo(tA);
        });

        final sos = docs.first.data();
        final status = (sos['status'] as String).toUpperCase();
        final timestamp = sos['timestamp'] as Timestamp?;
        final responseTime = sos['responseTimestamp'] as Timestamp?;
        
        // 1. PENDING
        if (status == 'PENDING' || status == 'REQUESTED') {
           // No Sound for Pending for Elderly as requested
           return _buildBox(
             color: Colors.red,
             header: l10n.emergency,
             msg: l10n.sosSentWaiting,
             icon: Icons.hourglass_empty,
             isProgress: true,
             l10n: l10n,
             diffInMinutes: 0,
           );
        }

        // 2. ACCEPTED / APPROVED / RESOLVED (Stable for 1 Hour)
        final effectiveTime = responseTime?.toDate() ?? DateTime.now();
        final diff = DateTime.now().difference(effectiveTime).abs();

        if (diff.inMinutes < 60) {
            Color color = Colors.green;
            String header = l10n.approved; 
            String msg = l10n.helpOnTheWay;
            IconData icon = Icons.support_agent;
            bool isApproved = false;

            if (status == 'RESOLVED') {
                msg = l10n.emergencyResolved;
                icon = Icons.check_circle;
                color = Colors.blue;
                header = l10n.emergencyResolved;
            } else if (status == 'REJECTED') {
                msg = l10n.emergencyClosed;
                color = Colors.grey;
                icon = Icons.cancel;
                header = l10n.emergencyClosed;
            } else if (status == 'ACCEPTED' || status == 'APPROVED') {
                isApproved = true;
            }

            if (isApproved && diff.inSeconds < 60) _triggerSound('APPROVED');

            return _buildBox(
              color: color,
              header: header,
              msg: msg,
              icon: icon,
              l10n: l10n,
              diffInMinutes: diff.inMinutes,
            );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) => SoundService.stopLoop());
        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildBox({
    required Color color,
    required String header,
    required String msg,
    required IconData icon,
    bool isProgress = false,
    required AppLocalizations l10n,
    required int diffInMinutes,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        border: Border.all(color: color, width: 2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          if (isProgress)
             SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3, color: color))
          else
             Icon(icon, size: 32, color: color),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(header, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 17)),
                Text(msg, style: const TextStyle(color: Colors.black87, fontSize: 14)),
                if (!isProgress)
                  Text(
                    l10n.msgClearTimer((60 - diffInMinutes).toString()),
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 11, fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}




