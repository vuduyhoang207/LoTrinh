#pragma once
// Local tangent plane in metres. Heading clockwise from north.
// Return distance to start (0 inside), or -1 when irrelevant.
double ahead(double east,double north,double course,double bearing,double length,double accuracy,double kmh);
int overspeed(double speed,double limit,double seconds,int active);
int due(double age);
